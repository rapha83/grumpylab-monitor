# Hardware and multiple GPUs

## Update the inventory

[Update the app in place](distribution.md#upgrade-an-existing-installation). Then update the component that collects readings on each computer.

- **QR pairing** — Launch the [wizard](pairing.md) under the same account and choose **Install or repair**. Keep the address, port and existing options. Hardware inventory accompanies basic readings even when optional service monitoring is off.
- **Manual SSH** — Update the [standalone collector](collector.md#manual-installation) under the monitoring account. Enable **Local collector** on the existing machine. Restricted accounts must permit its fixed query. The installer preserves the port file.

Check the CPU and GPUs in **Machines**. Older services still provide basic readings but may show only one GPU. Updating the collector does not require new keys, a new profile or changes to terminal and desktop access.

## Read GPU metrics

One GPU uses a single card. For two or three, select **All** or an individual GPU. Four or more use a menu. Selecting a GPU changes only that card. Machine summaries and alerts continue to use the aggregate.

| Metric | Interpretation |
| --- | --- |
| Utilization | Arithmetic mean of device percentages, giving each GPU equal weight. |
| Power and VRAM | Sums across GPUs. Sums and average use appear only with complete data. |
| Temperature and fan percentage | Highest available value. Passive cooling may have no fan reading. |
| Processes | GPU indices where available. A process using several GPUs shows its highest observed percentage. |
| History | Per-GPU use starts at the first compatible reading. Older aggregate data remains available. Additional series may reach the 4 MB limit before 24 hours. |

The inventory includes the processor and logical core count reported by the OS. It supports up to 32 GPUs per machine. Above that limit, the app flags incomplete inventory and omits totals and averages.

## Platform coverage

| Platform | How GrumpyLab reads the hardware |
| --- | --- |
| NVIDIA on Linux and Windows | [nvidia-smi](https://docs.nvidia.com/deploy/nvidia-smi/index.html) can report model, utilization, VRAM, temperature, power and fan percentage. On Linux, pmon can match processes to devices when SM use is available. |
| AMD or Intel on Linux | DRM identifies devices. sysfs and hwmon expose available readings, including [AMD sensors](https://docs.kernel.org/gpu/amdgpu/thermal.html). Some cards show a vendor and PCI ID instead of a product name. |
| AMD or Intel on Windows | CIM can identify GPUs without per-card telemetry. Windows counters supply per-process percentages. |
| Apple silicon | macOS identifies the chip and reports integrated GPU activity where available. Optional macmon readings extend the Mac panel. |

Only devices visible to the monitoring account through the OS and drivers appear. The inventory does not separate MIG instances. GPU inventory alone cannot identify which AI model uses each card.

## Power and cooling

On macOS, basic GPU utilization depends on the driver. [macmon](https://github.com/vladkens/macmon) in a supported location can add temperature, power and fan speed. The wizard does not install it.

Power is measured in watts and temperature in degrees Celsius. The Mac card shows the highest available fan speed and the detail view lists individual fans. Fan percentages from other drivers cannot be interpreted as RPM.
