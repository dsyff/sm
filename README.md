# SM 1.5 · MATLAB measurement automation

SM runs measurements in MATLAB. For example, you can sweep a gate voltage and watch the resistance change on a live plot.

Your **setup script** connects the instruments in your rack and names their channels. A **scan** tells SM what to change and what to measure at each point. In this example, voltage is the **set channel** and resistance is the **record channel**.

## Run a first scan without hardware

1. Check the [MATLAB requirements](docs/INSTRUMENT_DEPENDENCIES.md#setup-checks). On Windows, download the repository to `Desktop\sm-main` or `Desktop\sm-dev`. The demos prefer `sm-dev` if both exist.
2. Copy [demo_nE.m](demos/demo_nE.m) to a separate experiment folder and create a `data` subfolder. In a fresh MATLAB session, run the copy from the experiment folder. The scan editor and queue open.
3. Choose **File → Clear Scan** in the editor. In loop 1, click **Add Channel** and select `V_bg`. Set **Min** to `-1`, **Max** to `1` and **Points** to `5`.
4. Select `Rxx` under **Record** and **1D Plots**. Enter `FirstSweep` as the **Scan Name**.
5. Under **Data File**, click **File**, enter `FirstSweep.mat` in the `data` folder and confirm. Click **RUN**.

SM plots five simulated readings and saves them in a numbered MAT file. Use your run number to reopen the plot or load the data.

```matlab
smplot("data/001_FirstSweep.mat")
D = smload("data/001_FirstSweep.mat");
```

## Run your experiment

- Follow the [setup guide](docs/INSTRUMENT_SETUP_GUIDE.txt) to adapt a copy of [demo.m](demos/demo.m). Enable your instruments and check their addresses and limits before running it.
- Save settings with **File → Save Scan**. To run several scans in order, click **TO QUEUE** for each one, then **Start** in the queue.
- Learn how to [stop scans and analyze data](docs/SCANS.md) or [browse all guides](docs/README.md).
