# SM quick start

1. **Choose a setup.** Copy [demo_nE.m](demos/demo_nE.m) for a simulated experiment or adapt [demo.m](demos/demo.m) to your instruments. Run the copy from your experiment folder.
2. **Define a scan.** In the scan editor, choose a channel to sweep, its range and the number of points. Select the channels to record and plot at each point.
3. **Run it.** Click **RUN** for one scan. For a series, use **TO QUEUE** for each scan, then **Start** in the queue.
4. **Review the results.** Open the numbered MAT file with `smplot` or load its channels with `smload`.

[Try a five-point scan](README.md#run-a-first-scan-without-hardware) · [Browse the guides](docs/README.md)
