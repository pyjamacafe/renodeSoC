#include <stdint.h>

#define UART0_BASE      0x09000000UL

#define UART_DR         (*(volatile uint32_t *)(UART0_BASE + 0x00UL))
#define UART_FR         (*(volatile uint32_t *)(UART0_BASE + 0x18UL))
#define UART_IBRD       (*(volatile uint32_t *)(UART0_BASE + 0x24UL))
#define UART_FBRD       (*(volatile uint32_t *)(UART0_BASE + 0x28UL))
#define UART_LCR_H      (*(volatile uint32_t *)(UART0_BASE + 0x2CUL))
#define UART_CR         (*(volatile uint32_t *)(UART0_BASE + 0x30UL))

#define UART_FR_BUSY    (1U << 3)
#define UART_FR_TXFF    (1U << 5)

#define UART_LCR_H_FEN  (1U << 4)
#define UART_LCR_H_WLEN (3U << 5)   /* 8 data bits */

#define UART_CR_UARTEN  (1U << 0)
#define UART_CR_TXE     (1U << 8)
#define UART_CR_RXE     (1U << 9)

static void uart_init(void)
{
    /* Disable UART before reprogramming baud rate and line format. */
    UART_CR = 0;
    while (UART_FR & UART_FR_BUSY) {
    }

    /*
     * 115200 baud with 24 MHz UARTCLK:
     *   BRDI = floor(24,000,000 / (16 * 115,200)) = 13
     *   BRDF = round(0.020833... * 64)            = 1
     */
    UART_IBRD  = 13;
    UART_FBRD  = 1;
    UART_LCR_H = UART_LCR_H_WLEN | UART_LCR_H_FEN;  /* 8N1, FIFO enabled */
    UART_CR    = UART_CR_UARTEN | UART_CR_TXE | UART_CR_RXE;
}

static void uart_putc(char c)
{
    while (UART_FR & UART_FR_TXFF) {
    }
    UART_DR = (uint32_t)(unsigned char)c;
}

static void uart_puts(const char *s)
{
    while (*s != '\0') {
        uart_putc(*s++);
    }
}

static void uart_flush(void)
{
    while (UART_FR & UART_FR_BUSY) {
    }
}

void boot_main(void)
{
    uart_init();
    uart_puts("hello, world\r\n");
    uart_flush();
}
