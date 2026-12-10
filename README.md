# **Parameterized SPI Master-Slave Communication System**

## Overview

A Verilog-based SPI (Serial Peripheral Interface) Master-Slave communication system supporting all four SPI modes (Mode 0, 1, 2, and 3).

The project focuses on understanding and implementing serial communication, clock polarity and phase, FIFO-based buffering, ready-valid handshaking, and parameterized RTL design.

The SPI Master and SPI Slave communicate using the standard SPI signals: SCLK, MOSI, MISO, and CS_N.

## Features

- Support for all four SPI modes.
- Configurable clock divider.
- Configurable transaction length.
- Full-duplex SPI communication.
- FIFO-based TX and RX buffering.
- Ready-valid streaming interfaces.
- Parameterized SPI Slave datapath supporting 8-bit and 16-bit words.
- TX underrun detection.
- RX overrun detection.
- MISO output-enable control.
- Consecutive transactions without requiring a global reset.
- RX backpressure handling.

## Architecture

The design consists of three main RTL modules:

### 1. SPI Master

- Generates SCLK according to the selected SPI mode and clock divider.
- Controls transaction initiation and chip select.
- Supports streaming transmit and receive interfaces.
- Supports multiple bytes within a single transaction.

### 2. SPI Slave

- Synchronizes incoming SPI signals into the system clock domain.
- Detects SCLK edges and selects sampling/shifting events based on CPOL and CPHA.
- Implements parameterized TX and RX shift registers.
- Uses FIFO-based buffering.
- Supports ready-valid handshaking.
- Detects TX underrun and RX overrun conditions.

### 3. Asynchronous FIFO

A separately developed FIFO module using Gray-coded read and write pointers for independent-clock FIFO operation.

In the current SPI Slave integration, both FIFO clock inputs are connected to `sys_clk`, so the FIFOs function as buffers rather than independent-clock CDC bridges.

## Supported Configurations

| Configuration | Description |
|---|---|
| SPI modes | Mode 0, 1, 2, 3 |
| Slave datapath | 8-bit and 16-bit |
| Communication | Full duplex |
| Master interface | 8-bit streaming interface |
| Buffering | TX FIFO and RX FIFO |
| Verified divider | 5 |

The 16-bit slave configuration communicates with the existing 8-bit master by transferring two consecutive SPI bytes per 16-bit slave word under one chip-select assertion.

## Verification

Simulation was performed using Icarus Verilog.

Verified test scenarios include:

- Single-byte and multibyte communication.
- All four SPI modes.
- Consecutive transactions.
- CS deselection and reselection.
- Mode changes between transactions.
- RX backpressure.
- TX starvation and underrun reporting.
- 16-bit full-duplex communication.
- 16-bit RX backpressure.
- 16-bit TX starvation.

### 16-bit TX starvation example

When the slave has one 16-bit TX word available but the master requests two words:

Expected master receive stream:

`3C C3 00 00`

Expected slave receive words:

`A596 F05A`

Expected status:

- TX underrun = 1
- RX overrun = 0

The simulation successfully verified this behavior.

## Simulation

Compile the 8-bit integration testbench:

```bash
iverilog -g2005 -Wall -s SPI_testbench \
-o SPI_testbench_sim \
SPI_Master.v SPI_Slave.v Async_FIFO.v SPI_testbench.v
```

Run:

```bash
vvp SPI_testbench_sim
```

Compile the 16-bit integration testbench:

```bash
iverilog -g2005 -Wall -s SPI_testbench \
-o SPI_testbench_16bit_sim \
SPI_Master.v SPI_Slave.v Async_FIFO.v SPI_testbench_16bit.v
```

Run:

```bash
vvp SPI_testbench_16bit_sim
```

Waveforms can be inspected using GTKWave.

## Design Considerations and Limitations

- The system assumes `sys_clk` is sufficiently faster than SCLK.
- SPI mode must remain stable throughout a transaction.
- Divider 5 is the verified operating baseline for the current implementation.
- RX data is discarded if the RX FIFO is full, with the overrun flag indicating the condition.
- Incomplete RX words are discarded when CS is deasserted.
- TX and RX FIFO contents are retained across CS transactions.
- Error flags remain asserted until reset.
- Simulation verification does not replace FPGA synthesis, static timing analysis, CDC analysis, or hardware validation.

## Tools Used

- Verilog HDL (Verilog-2005)
- Icarus Verilog
- GTKWave
- Ubuntu / WSL

## Learning Outcomes

This project provided practical experience with:

- SPI protocol fundamentals.
- FSM-based RTL design.
- Clock-domain synchronization.
- FIFO architecture and handshaking.
- Parameterized Verilog design.
- Serial-to-parallel and parallel-to-serial conversion.
- Functional verification and corner-case testing.

## Future Improvements

- FPGA implementation and hardware validation.
- Timing optimization for higher SPI clock rates.
- Improved TX prefetch throughput.
- Additional parameter and boundary-condition testing.
- Synthesis and resource utilization analysis.
