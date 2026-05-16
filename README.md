# QPSK_lvgl

Zynq-7020 数字基带 QPSK 图片传输验证工程。

## 当前已验证功能

- Vivado 工程基于 `system_wrapper` block design。
- 新增 `qpsk_baseband_axi` AXI-Lite 外设，基地址 `0x43C00000`。
- QPSK 数字 IO 外部回环已通过：
  - `qpsk_tx_i_0 -> T9 -> U8 pin55`
  - `qpsk_rx_i_0 -> U10 -> U8 pin57`
  - `qpsk_tx_q_0 -> W9 -> U8 pin56`
  - `qpsk_rx_q_0 -> V8 -> U8 pin58`
- 内部 loopback、杜邦线外部 loopback、错误注入测试均通过。
- PS GEM0/lwIP TCP 服务可通过 `192.168.1.10:6001` 收发数据。
- PC 本地网页可上传图片，转为 `128x128` 灰度，经 Zynq QPSK 链路回传显示。

## 目录说明

- `FFT.xpr`：Vivado 工程入口。
- `FFT.srcs/`：Vivado 源码、block design、约束文件。
- `vitis_eth/qpsk_eth_echo/src/`：lwIP TCP + QPSK AXI 数据服务源码。
- `vitis_eth/qpsk_lvgl_platform/hw/`：当前导出的 XSA/bitstream/PS init 文件。
- `pc_web/`：PC 端本地网页和 Node TCP 桥接服务。

## PC 网页运行

确保板端运行 `qpsk_eth_echo`，电脑有线网卡设置到同一网段，例如：

```text
IP:   192.168.1.100
Mask: 255.255.255.0
```

然后在 PC 上运行：

```powershell
cd G:\zynq\FPGA_project\QPSK_lvgl\pc_web
npm start
```

浏览器打开：

```text
http://127.0.0.1:8080
```

## 关键寄存器

QPSK AXI 基地址：

```c
#define QPSK_BASEADDR 0x43C00000U
```

常用寄存器：

```text
0x00 CTRL
0x04 SYMBOL_DIV
0x08 TXDATA
0x0C RXDATA
0x10 STATUS
0x14 TX_COUNT
0x18 RX_COUNT
0x1C ERR_COUNT
0x20 ERROR_INJECT
```

## 注意

本仓库忽略了 Vivado/Vitis 的缓存、综合实现结果、Debug 输出和 workspace metadata。重新生成 bitstream 时，使用 Vivado 打开 `FFT.xpr`，完成 `Generate Bitstream` 后重新 `Export Hardware, Include bitstream` 并更新 Vitis platform。
