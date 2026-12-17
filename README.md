# Open-Source Coreboot + EDK2 UEFI for Supermicro X9SCM-F

Clean-room mainboard port (`supermicro/x9scm_f`), config, patches, and documentation for **Supermicro X9SCM-F** (LGA1155 Xeon E3-1200 / E3-1200 v2 + Intel C204 PCH + NCT6776F Super I/O + Nuvoton WPCM450R BMC) based on upstream **Coreboot** (`096fd34d`) with **Tianocore EDK2 UEFI (`MrChromebox`)**, **iPXE**, **CFR Setup UI (`F2`)**, **Wake-on-LAN (`WoL`)**, and **minimal Intel ME (`me_cleaner -S`)**.

> **Zero Proprietary Blobs Included:** This repository contains **only open-source configuration, ASL/C/Kconfig mainboard files, patches, layout dumps, and docs**. You must extract proprietary binary blobs (`descriptor.bin`, `me.bin`, `gbe.bin`, and Matrox G200eW Option ROM `pci102b,0532.rom`) legally from your own X9SCM-F SPI flash backup or vendor image.

---

## ⚠️ Hardware Damage & No-Warranty Disclaimer

**READ CAREFULLY BEFORE BUILDING OR FLASHING:**
- Flashing host BIOS SPI (`W25Q64` / `8 MiB`) carries real risk of rendering your motherboard unbootable if Flash Descriptor (`IFD`), GbE, ME, or Bootblock regions are corrupted.
- **No Warranty / No Liability:** Provided **"AS IS"** under GPL-2.0-only without warranty of any kind. The author(s) and contributors are **not responsible for bricked motherboards, corrupted SPI chips, failed ME updates, hardware damage, or data loss**.
- **Always back up your full 8 MiB stock SPI dump first** and keep an **external SOIC-8 SPI clip programmer (e.g., CH341A + `flashrom`)** ready before internal flashing. Note: `BOOTMEDIA_LOCK_NONE` is intentional so internal updates work cleanly, and `JPME1` only temporarily unlocks ME write-protection if needed during an initial ME shrink.

## 🤖 LLM-Assisted Development Disclosure

Large Language Models (LLMs) were used during development of this repository to assist with:
- Auditing ACPI DSDT (`_PRW` / `GPE0_EN`), PCIe slot routing (`devicetree.cb`), NCT6776F Super I/O & WPCM450 SOL (`UAR3`) mapping
- Drafting config presets, ME patch cleanup, and parity/recovery documentation

All builds were compiled with upstream Coreboot toolchains and validated against real Supermicro X9SCM-F hardware (Coreboot serial console `ttyS0`, TrueNAS SCALE `25.10.8`, IPMI KCS `IPI0001:00`, SOL `ttyS2`, `cbfstool`/`ifdtool`/`me_cleaner -c` inspection).

---

## Stock AMI `2.3a` BIOS vs. Coreboot + EDK2 Parity Matrix

| Feature | Stock AMI `2.3a` BIOS | Open Coreboot + EDK2 (`x9scm_f_uefi_defconfig`) | Notes |
| :--- | :--- | :--- | :--- |
| **CPU & RAM (ECC)** | Xeon E3-1200 / v2, ECC UDIMM | Native Coreboot Sandy/Ivy Bridge raminit + `ECC` | Cached in `RW_MRC_CACHE` (`64 KiB`) |
| **Power & Performance** | Turbo Boost, C0–C7S, VMX/VT-d (`DMAR`) | `CONFIG_ENABLE_VMX=y`, VT-d `DMAR`, Turbo, C-states, `DECOMPRESS_OFAST` | Boot timeout `3s`; `CACHE_MRC_SETTINGS=y` (note `NORTHBRIDGE_INTEL_SANDYBRIDGE` forces `PCIEXP_ASPM=y` in Kconfig; override at OS level via `pcie_aspm=off` if desired) |
| **PCIe Expansion Slots** | Slots 4/5/6/7 | Slot 6 (`PEG10` x8), Slot 5 (`PEG11` x4), Slot 7 (`PEG60` x8), Slot 4 (`RP1` x4) | Verified in `devicetree.cb` |
| **Dual Intel GbE NICs** | Intel 82579LM (PHY `GLAN`) + 82574L (`RP05`) | Enabled with PCIe & GbE descriptor routing | Shares BMC RMII NCSI on LAN1 when failover enabled |
| **Wake-on-LAN (WoL)** | Supported | **Enabled:** `GLAN` `_PRW {0x0D, 0x04}`, `RP05` `_PRW {0x09, 0x04}`, PCH `gpe0_en = "0x00002a00"` | Verified in compiled `fallback/dsdt.aml` (`iasl`) |
| **SATA AHCI** | 6 ports (P0–P1 6Gb/s, P2–P5 3Gb/s) | PCH C204 AHCI (`0:1f.2`), all 6 ports enabled | Verified under TrueNAS SCALE ZFS pool |
| **USB 2.0** | 14 EHCI ports (rear/internal/BMC HID+CD) | All 14 EHCI ports mapped + virtual BMC HID/CDROM working | EHCI #1 + EHCI #2 |
| **Onboard VGA (Matrox G200eW)** | Vendor VBIOS + UEFI | Stock extracted Option ROM (`pci102b,0532.rom`) + RealMode init + VESA mode `0x118` | **Linux OS Note:** add `initcall_blacklist=framebuffer_driver_init` so `mgag200` claims VRAM |
| **Super I/O & Serial** | NCT6776F COM1/COM2/KBC/HWM + BMC COM3 SOL | NCT6776F COM1 (`0x3f8`), COM2 (`0x2f8`), PS/2 KBC, HWM + WPCM450 SOL (`UAR3` `0x3e8` IRQ 10 -> Linux `ttyS2`) | Verified with Open Buildroot BMC SOL |
| **IPMI KCS Interface** | `0xCA2/0xCA3` (`IPI0001:00`) | Registered via `drivers/ipmi/kcs` in `devicetree.cb` | Works out-of-the-box with `bmc-ipmid` |
| **Intel ME** | Full stock ME `7.x` (~1.5 MiB) | Minimal ME via `me_cleaner.py -S` (`AltMeDisable` set, valid `FTPR` RSA) + `me.c` patch | Requires `0001-bd82x6x-me-respect-lock-management-engine.patch` |
| **Setup UI & Boot** | AMI Aptio Setup + CSM/UEFI | **EDK2 Full Screen UEFI + CFR (`F2`) + EFI Shell + iPXE + `SMMSTORE` (`256 KiB`)** | No legacy CSM in UEFI build (`x9scm_f_coreboot_defconfig` holds older X9SCL SeaBIOS reference) |
| **BMC Compatibility (WPCM450)** | **Only boots stock ATEN BMC** (hangs with Linux 6.x BMC) | **Boots BOTH stock ATEN BMC and Open Buildroot Linux 6.9 BMC** | Mainboard-level advantage |

---

## Repository Layout

```text
.
├── mainboard/supermicro/x9scm_f/           # Drop into coreboot/src/mainboard/supermicro/x9scm_f
│   ├── devicetree.cb                         # C204 PCH, slots 4–7, AHCI, GbE, LPC/KCS, SIO, gpe0_en
│   ├── dsdt.asl + acpi/{ec,platform,superio}.asl
│   ├── early_init.c, gpio.c, hda_verb.c, cfr.c, Kconfig, Makefile.mk
├── patches/
│   ├── 0001-bd82x6x-me-respect-lock-management-engine.patch  # Guard intel_me_hide() on LOCK_MANAGEMENT_ENGINE
│   └── seabios-x9scm-f-hw-summary.patch      # Legacy SeaBIOS hardware summary helper
├── configs/
│   ├── x9scm_f_uefi_defconfig                # Production Coreboot + EDK2 UEFI + WoL + me_cleaner -S
│   └── x9scm_f_coreboot_defconfig            # Legacy SeaBIOS X9SCL reference config
├── dumps/
│   ├── cbfstool_print.txt                    # Verified CBFS contents (`cbfstool print`)
│   ├── fmap_layout.txt                       # Verified FMAP layout (`RW_MRC_CACHE`, `SMMSTORE`, `COREBOOT`)
│   └── ifdtool_dump.txt                      # Verified 8 MiB Cougar Point IFD/VSCC layout
└── docs/                                     # Board architecture, reserved headers (`J29`/`J31`), BMC BIOS update analysis
```

---

## Building From Source (Step-by-Step)

1. **Back up your own board's 8 MiB SPI flash and extract blobs legally:**
   ```bash
   flashrom -p internal -r stock_8m.rom
   mkdir -p blobs
   ifdtool -x stock_8m.rom
   mv flashregion_0_flashdescriptor.bin blobs/descriptor.bin
   mv flashregion_2_intel_me.bin        blobs/me.bin
   mv flashregion_3_gbe.bin             blobs/gbe.bin
   # Also extract Matrox G200eW Option ROM (PCI 102b:0532) from stock BIOS into blobs/pci102b,0532.rom
   ```
2. **Clone upstream Coreboot (`096fd34d` or matching Cougar Point / SNB tree) and apply mainboard + patch:**
   ```bash
   git clone https://review.coreboot.org/coreboot.git
   cd coreboot && git checkout 096fd34d
   git submodule update --init --checkout
   git apply ../supermicro-x9scm-f-coreboot/patches/0001-bd82x6x-me-respect-lock-management-engine.patch
   cp -a ../supermicro-x9scm-f-coreboot/mainboard/supermicro/x9scm_f src/mainboard/supermicro/x9scm_f
   ```
3. **Copy config and adjust blob paths (`../blobs/...`), then build:**
   ```bash
   cp ../supermicro-x9scm-f-coreboot/configs/x9scm_f_uefi_defconfig .config
   # Update CONFIG_*_PATH in .config to match your blobs/ directory
   make olddefconfig
   make crossgcc-i386 CPUS=$(nproc)
   make -j$(nproc)
   ```
4. **Verify before flashing:**
   ```bash
   util/me_cleaner/me_cleaner.py -c build/coreboot.rom
   build/cbfstool build/coreboot.rom print
   ```

---

## TrueNAS SCALE / Linux OS Kernel Parameter Note

When booting **TrueNAS SCALE / Linux** on Coreboot + Matrox G200eW (`pci102b,0532.rom`), add `initcall_blacklist=framebuffer_driver_init` to your kernel command line (or TrueNAS ZFS boot options) so the early EFI simple-framebuffer driver does not lock the PCI BAR away from `mgag200.ko` (fixing BMC KVM video capture after handoff).

---

## Upstream Credits & License

Licensed under **GNU General Public License v2.0 only (`GPL-2.0-only`)** — see `LICENSE`.

Built on upstream open-source work by:
- **Coreboot** project & `supermicro/x9scl` / Cougar Point (`bd82x6x`) / Sandy Bridge (`northbridge/intel/sandybridge`) contributors
- **Tianocore EDK2** & **MrChromebox** UEFIPayload maintainers
- **iPXE** & **`me_cleaner`** (Nicola Corna)
