/* SPDX-License-Identifier: GPL-2.0-only */

#include <boot/coreboot_tables.h>
#include <cpu/intel/model_206ax/cfr.h>
#include <drivers/option/cfr_frontend.h>
#include <southbridge/intel/bd82x6x/cfr.h>

DEFINE_RP_ENABLE_OPTION(1, "PCIe Slot 4 (x4)");
DEFINE_RP_ENABLE_OPTION(5, "Onboard LAN1 (Intel 82574L)");

static struct sm_obj_form pcie = {
	.ui_name = "PCH PCIe",
	.obj_list = (const struct sm_object *[]) {
		&pcie_rp1,
		&pcie_rp5,
		NULL
	},
};

static struct sm_obj_form system = {
	.ui_name = "System",
	.obj_list = (const struct sm_object *[]) {
		&hyper_threading,
		&sata_mode,
		&nmi,
		NULL
	},
};

static struct sm_obj_form power = {
	.ui_name = "Power",
	.obj_list = (const struct sm_object *[]) {
		&power_on_after_fail,
		NULL
	},
};

static struct sm_obj_form *sm_root[] = {
	&system,
	&power,
	&pcie,
	NULL
};

void mb_cfr_setup_menu(struct lb_cfr *cfr_root)
{
	cfr_write_setup_menu(cfr_root, sm_root);
}
