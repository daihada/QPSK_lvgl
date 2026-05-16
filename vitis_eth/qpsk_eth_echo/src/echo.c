/*
 * Copyright (C) 2009 - 2019 Xilinx, Inc.
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without modification,
 * are permitted provided that the following conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright notice,
 *    this list of conditions and the following disclaimer.
 * 2. Redistributions in binary form must reproduce the above copyright notice,
 *    this list of conditions and the following disclaimer in the documentation
 *    and/or other materials provided with the distribution.
 * 3. The name of the author may not be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR IMPLIED
 * WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
 * MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT
 * SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
 * EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT
 * OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
 * IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY
 * OF SUCH DAMAGE.
 *
 */

#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "xil_io.h"

#include "lwip/err.h"
#include "lwip/tcp.h"
#if defined (__arm__) || defined (__aarch64__)
#include "xil_printf.h"
#endif
#define QPSK_BASEADDR      0x43C00000U

#define QPSK_CTRL          (QPSK_BASEADDR + 0x00U)
#define QPSK_SYMBOL_DIV    (QPSK_BASEADDR + 0x04U)
#define QPSK_TXDATA        (QPSK_BASEADDR + 0x08U)
#define QPSK_RXDATA        (QPSK_BASEADDR + 0x0CU)
#define QPSK_STATUS        (QPSK_BASEADDR + 0x10U)
#define QPSK_TX_COUNT      (QPSK_BASEADDR + 0x14U)
#define QPSK_RX_COUNT      (QPSK_BASEADDR + 0x18U)
#define QPSK_ERR_COUNT     (QPSK_BASEADDR + 0x1CU)
#define QPSK_ERROR_INJECT  (QPSK_BASEADDR + 0x20U)

#define CTRL_ENABLE        0x01U
#define CTRL_SOFT_RESET    0x02U
#define CTRL_LOOPBACK      0x04U
#define CTRL_CLEAR_STATS   0x10U

static void qpsk_init_external(void)
{
    Xil_Out32(QPSK_CTRL, CTRL_SOFT_RESET);
    Xil_Out32(QPSK_SYMBOL_DIV, 100U);
    Xil_Out32(QPSK_ERROR_INJECT, 0U);

    Xil_Out32(QPSK_CTRL, CTRL_ENABLE | CTRL_CLEAR_STATS);
    Xil_Out32(QPSK_CTRL, CTRL_ENABLE);

    xil_printf("QPSK external wire loopback enabled\r\n");
    xil_printf("QPSK STATUS = 0x%08lx\r\n", (unsigned long)Xil_In32(QPSK_STATUS));
}

static int qpsk_transfer_byte(uint8_t tx, uint8_t *rx)
{
    uint32_t v;
    uint32_t timeout = 1000000U;

    Xil_Out32(QPSK_TXDATA, tx);

    while (timeout--) {
        v = Xil_In32(QPSK_RXDATA);
        if (v & 0x100U) {
            *rx = (uint8_t)(v & 0xFFU);
            return 0;
        }
    }

    return -1;
}

int transfer_data() {
	return 0;
}

void print_app_header()
{
#if (LWIP_IPV6==0)
	xil_printf("\n\r\n\r-----lwIP TCP echo server ------\n\r");
#else
	xil_printf("\n\r\n\r-----lwIPv6 TCP echo server ------\n\r");
#endif
	xil_printf("TCP packets sent to port 6001 will be echoed back\n\r");
}

err_t recv_callback(void *arg, struct tcp_pcb *tpcb,
                               struct pbuf *p, err_t err)
{
	/* do not read the packet if we are not in ESTABLISHED state */
	if (!p) {
		tcp_close(tpcb);
		tcp_recv(tpcb, NULL);
		return ERR_OK;
	}

	/* indicate that the packet has been received */
	tcp_recved(tpcb, p->tot_len);

	static uint8_t outbuf[1600];

	for (struct pbuf *q = p; q != NULL; q = q->next) {
	    uint8_t *in = (uint8_t *)q->payload;

	    if (q->len > sizeof(outbuf)) {
	        xil_printf("pbuf too large: %d\r\n", q->len);
	        pbuf_free(p);
	        return ERR_BUF;
	    }

	    for (u16_t i = 0; i < q->len; i++) {
	        if (qpsk_transfer_byte(in[i], &outbuf[i]) != 0) {
	            xil_printf("QPSK timeout at byte %d\r\n", i);
	            outbuf[i] = 0;
	        }
	    }

	    if (tcp_sndbuf(tpcb) > q->len) {
	        err = tcp_write(tpcb, outbuf, q->len, TCP_WRITE_FLAG_COPY);
	        if (err != ERR_OK) {
	            xil_printf("tcp_write failed: %d\r\n", err);
	            break;
	        }
	    } else {
	        xil_printf("no space in tcp_sndbuf\r\n");
	        break;
	    }
	}

	tcp_output(tpcb);

	xil_printf("QPSK TCP chunk done, TX=%lu RX=%lu ERR=%lu\r\n",
	           (unsigned long)Xil_In32(QPSK_TX_COUNT),
	           (unsigned long)Xil_In32(QPSK_RX_COUNT),
	           (unsigned long)Xil_In32(QPSK_ERR_COUNT));

	pbuf_free(p);

	return ERR_OK;

}

err_t accept_callback(void *arg, struct tcp_pcb *newpcb, err_t err)
{
	static int connection = 1;

	/* set the receive callback for this connection */
	tcp_recv(newpcb, recv_callback);

	/* just use an integer number indicating the connection id as the
	   callback argument */
	tcp_arg(newpcb, (void*)(UINTPTR)connection);

	/* increment for subsequent accepted connections */
	connection++;

	return ERR_OK;
}


int start_application()
{
	struct tcp_pcb *pcb;
	err_t err;
	unsigned port = 6001;

	qpsk_init_external();


	/* create new TCP PCB structure */
	pcb = tcp_new_ip_type(IPADDR_TYPE_ANY);
	if (!pcb) {
		xil_printf("Error creating PCB. Out of Memory\n\r");
		return -1;
	}

	/* bind to specified @port */
	err = tcp_bind(pcb, IP_ANY_TYPE, port);
	if (err != ERR_OK) {
		xil_printf("Unable to bind to port %d: err = %d\n\r", port, err);
		return -2;
	}

	/* we do not need any arguments to callback functions */
	tcp_arg(pcb, NULL);

	/* listen for connections */
	pcb = tcp_listen(pcb);
	if (!pcb) {
		xil_printf("Out of memory while tcp_listen\n\r");
		return -3;
	}

	/* specify callback to use for incoming connections */
	tcp_accept(pcb, accept_callback);

	xil_printf("TCP echo server started @ port %d\n\r", port);

	return 0;
}
