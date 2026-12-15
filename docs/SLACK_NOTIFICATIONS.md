# Slack notifications for queued scans

The queue can send the saved PNG, MAT file and run status to individual Slack accounts or to a group channel. A stopped scan includes the reason. The scan editor's **RUN** button runs a single scan without queue notifications.

## Choose recipients

Create `secrets.env` beside the [main README](../README.md). This file is ignored by Git. Keep the real token there and out of recipes and demos. The image and data uploads require an API token. A webhook alone cannot upload the files.

```dotenv
slack_notification_api_token=xoxb-your-bot-token
```

**For private messages**, set the recipient in your copy of the setup script before `smready(recipe)`. For one account, use a single email address. For separate messages to multiple people in the bot's workspace, use a string array.

```matlab
recipe.slack_notification_account_email = ["you@example.com", "colleague@example.com"];
```

**For a group channel**, leave the recipe email empty (`""`) and add the channel ID to `secrets.env`.

```dotenv
slack_notification_channel_id=C0123456789
```

A nonempty `slack_notification_account_email` in `secrets.env` overrides the recipe and channel ID. It accepts comma-separated email addresses. Omit that setting if different experiments should use different recipients.

## Apply and check the settings

Rerun the setup script while the rack is idle. `sminit` reads the file and `smready` passes the settings to the engine. Check the queue's recipient list before starting. Hover over it for the full list.

- SM trims addresses, ignores blanks, removes case-insensitive duplicates and caches resolved user IDs. A delivery failure is logged and the queue continues trying the remaining recipients.
- Messages include the computer username, setup script, duration and cryostat inferred from instrument classes. Starting from the Command Window gives the label `Command Window`.
- SM recognizes Montana 1, Montana 2, attoDRY, OptiCool, Cmag (`instrument_4GMPS`), Strain controller, MPMS3 and FourNine. Multiple matches appear together. A rack with no match shows `Unknown`. Identification does not query hardware.
- If a notification is missing, check the MATLAB log and confirm the scan produced both the PNG and MAT file. [Finish errors](SCANS.md#if-a-scan-ends-early-or-the-plot-freezes) can leave a valid MAT file without an image.
