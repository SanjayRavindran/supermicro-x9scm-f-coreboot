/* SPDX-License-Identifier: GPL-2.0-or-later */

#define SUPERIO_DEV		SIO0
#define SUPERIO_PNP_BASE	0x2e
#undef NCT6776_SHOW_PP
#define NCT6776_SHOW_SP1
#define NCT6776_SHOW_SP2
#define NCT6776_SHOW_KBC
#undef NCT6776_SHOW_GPIO
#define NCT6776_SHOW_HWM

#include <superio/nuvoton/nct6776/acpi/superio.asl>

/* BMC WPCM450 SOL UART (LDN 2 @ 0x03e8 IRQ 10 -> /dev/ttyS2) */
Device (UAR3)
{
	Name (_HID, EisaId ("PNP0501"))
	Name (_UID, 3)
	Name (_CRS, ResourceTemplate ()
	{
		IO (Decode16, 0x03E8, 0x03E8, 0x01, 0x08)
		IRQNoFlags () { 10 }
	})
	Method (_STA, 0, NotSerialized)
	{
		Return (0x0F)
	}
}
