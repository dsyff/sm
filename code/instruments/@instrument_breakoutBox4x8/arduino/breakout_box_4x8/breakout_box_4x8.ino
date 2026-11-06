#include <SPI.h>

// Classic Nano, Electronic breakout box v1/v2. See the class-folder README.
// All buffers have fixed size; no String, heap allocation, or EEPROM writes.
static const uint8_t LATCH = 10, ENABLE_N = A2, COIL_SENSE = A0;
static const uint8_t SET_BITS[8] = {0, 2, 4, 6, 15, 13, 8, 10};
static const uint8_t RESET_BITS[8] = {1, 3, 5, 7, 14, 12, 9, 11};
static uint8_t state[4] = {}, target[4] = {}, coils[8] = {};
static char command[5];
static uint8_t length = 0, known = 0; // One known-state bit per measurement row.
static bool overflow = false;
static unsigned long lastByte = 0;

// A0 senses half the coil rail against the Nano's nominal 5 V reference.
// This is a power-presence guard, not a calibrated voltage measurement.
static bool powerGood() {
  const int adc = analogRead(COIL_SENSE);
  return adc >= 450 && adc <= 575;
}

static void selectCoil(uint8_t row, uint8_t device, bool connect) {
  const uint8_t bit = connect ? SET_BITS[device - 1] : RESET_BITS[device - 1];
  coils[2 * row + bit / 8] |= uint8_t(1U << (bit % 8));
}

static bool pulse() {
  bool active = false;
  for (uint8_t i = 0; i < 8; ++i) active |= coils[i] != 0;
  if (!active) return true;
  if (!powerGood()) return false;
  // Outputs stay disabled until the entire 64-bit shift chain is verified.
  for (int8_t i = 7; i >= 0; --i) SPI.transfer(coils[i]);
  bool matched = true;
  for (int8_t i = 7; i >= 0; --i) matched &= SPI.transfer(coils[i]) == coils[i];
  if (!matched) return false;
  digitalWrite(LATCH, HIGH);
  digitalWrite(LATCH, LOW);
  digitalWrite(ENABLE_N, LOW);
  delay(10);  // Panasonic specifies a minimum 10 ms set/reset pulse.
  digitalWrite(ENABLE_N, HIGH);
  // Clear both registers after every pulse, with outputs still disabled.
  for (uint8_t i = 0; i < 8; ++i) SPI.transfer(0);
  digitalWrite(LATCH, HIGH);
  digitalWrite(LATCH, LOW);
  delay(2);  // Additional contact-settling margin, not continuity feedback.
  return powerGood();
}

static void replyState() {
  char reply[6] = {'S', '?', '?', '?', '?', '\n'};
  for (uint8_t row = 0; row < 4; ++row)
    if (known & (1U << row)) reply[row + 1] = '0' + state[row];
  Serial.write(reinterpret_cast<const uint8_t *>(reply), sizeof(reply));
}

static bool resetAll() {
  known = 0;
  // Four coils at once (~112 mA), never all 32 through the 0.5 A input PPTC.
  for (uint8_t device = 1; device <= 8; ++device) {
    memset(coils, 0, sizeof(coils));
    for (uint8_t row = 0; row < 4; ++row) selectCoil(row, device, false);
    if (!pulse()) return false;
  }
  memset(state, 0, sizeof(state));
  known = 15;
  return true;
}

static void execute() {
  if (length == 1 && command[0] == 'I') {
    Serial.print(F("EBB4X8 2\n"));
    return;
  }
  if (length == 1 && command[0] == 'P') {
    Serial.print('P');
    Serial.print(analogRead(COIL_SENSE));
    Serial.print('\n');
    return;
  }
  if (!powerGood()) {
    known = 0;
    Serial.print(F("E4\n"));
    return;
  }
  if (length == 1 && command[0] == 'F') {
    if (!resetAll()) Serial.print(F("E5\n"));
    else replyState();
    return;
  }
  if (length == 1 && command[0] == 'G') {
    replyState();
    return;
  }
  memcpy(target, state, sizeof(target));
  uint8_t requested = 0;
  if (length == 5 && command[0] == 'A') {
    requested = 15;
    for (uint8_t row = 0; row < 4; ++row) {
      if (command[row + 1] < '0' || command[row + 1] > '8') {
        Serial.print(F("E3\n"));
        return;
      }
      target[row] = command[row + 1] - '0';
    }
  } else if (length == 3 && command[0] == 'M') {
    if (command[1] < '1' || command[1] > '4' || command[2] < '0' || command[2] > '8') {
      Serial.print(F("E3\n"));
      return;
    }
    target[command[1] - '1'] = command[2] - '0';
    requested = 1U << (command[1] - '1');
  } else {
    Serial.print(F("E1\n"));
    return;
  }
  // Complete every new connection BEFORE opening any old connection.
  memset(coils, 0, sizeof(coils));
  for (uint8_t row = 0; row < 4; ++row) {
    const uint8_t bit = 1U << row;
    if ((requested & bit) && target[row] && (!(known & bit) || state[row] != target[row]))
      selectCoil(row, target[row], true);
  }
  if (!pulse()) {
    known = 0;
    Serial.print(F("E5\n"));
    return;
  }
  // Unknown rows may have any contacts latched. Preserve the new contact and
  // reset all other contacts only on explicitly addressed rows, <=4 coils.
  memset(coils, 0, sizeof(coils));
  uint8_t count = 0;
  for (uint8_t row = 0; row < 4; ++row) {
    const uint8_t bit = 1U << row;
    if (!(requested & bit)) continue;
    for (uint8_t device = 1; device <= 8; ++device) {
      if (device == target[row] || ((known & bit) && device != state[row])) continue;
      selectCoil(row, device, false);
      if (++count == 4) {
        if (!pulse()) {
          known = 0;
          Serial.print(F("E5\n"));
          return;
        }
        memset(coils, 0, sizeof(coils));
        count = 0;
      }
    }
  }
  if (!pulse()) {
    known = 0;
    Serial.print(F("E5\n"));
    return;
  }
  for (uint8_t row = 0; row < 4; ++row)
    if (requested & (1U << row)) state[row] = target[row];
  known |= requested;
  replyState();
}

void setup() {
  digitalWrite(ENABLE_N, HIGH);
  pinMode(ENABLE_N, OUTPUT);
  digitalWrite(LATCH, LOW);
  pinMode(LATCH, OUTPUT);
  SPI.begin();
  SPI.beginTransaction(SPISettings(1000000, MSBFIRST, SPI_MODE0));
  for (uint8_t i = 0; i < 8; ++i) SPI.transfer(0);
  digitalWrite(LATCH, HIGH);
  digitalWrite(LATCH, LOW);
  Serial.begin(500000);
  // Latching contacts retain their physical state; boot never pulses a coil.
  known = 0;
}

void loop() {
  if (!powerGood()) known = 0;
  // Discard a partial abandoned command; nothing executes without LF.
  if ((length || overflow) && millis() - lastByte > 100) {
    length = 0;
    overflow = false;
  }
  while (Serial.available()) {
    const char byte = Serial.read();
    lastByte = millis();
    if (byte == '\n') {
      if (overflow) Serial.print(F("E2\n"));
      else execute();
      length = 0;
      overflow = false;
    } else if (length < sizeof(command)) {
      command[length++] = byte;
    } else {
      overflow = true;  // Discard the WHOLE overlong line, never execute its suffix.
    }
  }
}
