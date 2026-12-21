#!/usr/bin/env bash
set -euo pipefail

# Portable reproducible build & verification script for Supermicro X9SCM-F
# Coreboot + MrChromebox EDK2 UEFI + pinned HTTPS CBFS iPXE.
#
# Modes:
#   - Local full-ROM build: place user-extracted blobs (descriptor.bin, me.bin,
#     gbe.bin, pci102b,0532.rom) in $ROOT_DIR/blobs/ -> builds full 8 MiB ROM.
#   - Blob-free CI build: set CI_MODE=1 (or omit blobs) -> builds verified
#     BIOS-region image with zero proprietary blobs.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="${ROOT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
COREBOOT_DIR="${COREBOOT_DIR:-$ROOT_DIR/coreboot}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/outputs}"
RELEASE_TAG="${RELEASE_TAG:-custom}"
EDK2_CACHE_FD="${EDK2_CACHE_FD:-}"
IPXE_EFI_FILE="${IPXE_EFI_FILE:-}"
CI_MODE="${CI_MODE:-auto}"

if [ -d /opt/xgcc/bin ]; then
  export PATH="/opt/xgcc/bin:$PATH"
fi

if [ ! -d "$COREBOOT_DIR/src/mainboard/supermicro" ]; then
  echo "ERROR: COREBOOT_DIR='$COREBOOT_DIR' is not a valid coreboot checkout." >&2
  exit 1
fi

# Hard safety rule check: never allow NCT6776F HWM 0x0a35/0x0a36 writes in early_init.c
if grep -qE '0x0?a3[56]' "$ROOT_DIR/mainboard/supermicro/x9scm_f/early_init.c"; then
  echo "ERROR: Safety check failed — forbidden NCT6776F HWM 0x0a35/0x0a36 write found in early_init.c!" >&2
  exit 1
fi

# Auto-detect blob-free CI mode vs full-ROM local mode
if [ "$CI_MODE" = "auto" ]; then
  if [ -f "$ROOT_DIR/blobs/descriptor.bin" ] && [ -f "$ROOT_DIR/blobs/me.bin" ] && \
     [ -f "$ROOT_DIR/blobs/gbe.bin" ] && [ -f "$ROOT_DIR/blobs/pci102b,0532.rom" ]; then
    CI_MODE=0
  else
    CI_MODE=1
  fi
fi

if [ "$CI_MODE" = "1" ]; then
  DEFCONFIG="${DEFCONFIG:-$ROOT_DIR/configs/x9scm_f_uefi_ci_defconfig}"
  MODE_LABEL="ci-blobfree"
else
  DEFCONFIG="${DEFCONFIG:-$ROOT_DIR/configs/x9scm_f_uefi_defconfig}"
  MODE_LABEL="full"
fi

if [ ! -f "$DEFCONFIG" ]; then
  echo "ERROR: DEFCONFIG='$DEFCONFIG' not found." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"

echo "[1/6] Installing mainboard/supermicro/x9scm_f into $COREBOOT_DIR"
rm -rf "$COREBOOT_DIR/src/mainboard/supermicro/x9scm_f"
cp -a "$ROOT_DIR/mainboard/supermicro/x9scm_f" "$COREBOOT_DIR/src/mainboard/supermicro/x9scm_f"

echo "[2/6] Preparing and patching MrChromebox EDK2 UefiPayloadPkg workspace"
EDK2_DIR="$COREBOOT_DIR/payloads/external/edk2/workspace/mrchromebox"
EDK2_REV="$(sed -n 's/^CONFIG_EDK2_TAG_OR_REV="\([^"]*\)"$/\1/p' "$DEFCONFIG" | head -n 1)"
EDK2_REV="${EDK2_REV:-f248a68be339831b69a880d9c932a6a3cf3c461a}"
if [ ! -d "$EDK2_DIR/.git" ]; then
  mkdir -p "$(dirname "$EDK2_DIR")"
  git clone --recurse-submodules -j5 https://github.com/mrchromebox/edk2 "$EDK2_DIR"
  git -C "$EDK2_DIR" checkout --detach "$EDK2_REV" -f
  git -C "$EDK2_DIR" submodule update --init --checkout --recursive
fi
PATCH_EDK2="$ROOT_DIR/patches/0001-edk2-x9scm-f-boot-secureboot-cbfs-ipxe.patch"
if git -C "$EDK2_DIR" apply --check "$PATCH_EDK2" >/dev/null 2>&1; then
  git -C "$EDK2_DIR" apply "$PATCH_EDK2"
  echo "Applied $(basename "$PATCH_EDK2")."
elif git -C "$EDK2_DIR" apply --reverse --check "$PATCH_EDK2" >/dev/null 2>&1; then
  echo "$(basename "$PATCH_EDK2") already applied."
else
  echo "ERROR: Failed to apply $(basename "$PATCH_EDK2") cleanly on $EDK2_DIR" >&2
  exit 1
fi

pushd "$COREBOOT_DIR" >/dev/null

echo "[3/6] Generating .config from $DEFCONFIG (mode=$MODE_LABEL)"
sed -e "s|\"blobs/|\"$ROOT_DIR/blobs/|g" "$DEFCONFIG" > .config
sed -i '/^CONFIG_LOCALVERSION=/d' .config
echo "CONFIG_LOCALVERSION=\"-x9scm-f-${RELEASE_TAG}\"" >> .config
make olddefconfig UPDATED_SUBMODULES=1

if [ -n "$EDK2_CACHE_FD" ] && [ -f "$EDK2_CACHE_FD" ] && [ "${FORCE_REBUILD_EDK2:-0}" != "1" ]; then
  mkdir -p build
  cp -f "$EDK2_CACHE_FD" build/UEFIPAYLOAD.fd
  touch build/UEFIPAYLOAD.fd
  echo "Reusing cached EDK2 payload: $EDK2_CACHE_FD"
fi

echo "[4/6] Building Coreboot + EDK2 UefiPayloadPkg ($MODE_LABEL)"
rm -f build/coreboot.rom build/coreboot.pre build/fmap.fmd build/fmap.fmap build/fmap_config.h
make -j"$(nproc)" UPDATED_SUBMODULES=1

if [ -n "$EDK2_CACHE_FD" ] && [ -f build/UEFIPAYLOAD.fd ] && { [ ! -f "$EDK2_CACHE_FD" ] || [ "${FORCE_REBUILD_EDK2:-0}" = "1" ]; }; then
  mkdir -p "$(dirname "$EDK2_CACHE_FD")"
  cp -f build/UEFIPAYLOAD.fd "$EDK2_CACHE_FD"
fi

EDK2_REPORT="$COREBOOT_DIR/payloads/external/edk2/workspace/Build/UefiPayloadPkgX64/UEFIPAYLOAD.txt"
if [ -f "$EDK2_REPORT" ]; then
  echo "=== EDK2 MODULE AUDIT (CBFS Assets, NVMe, Secure Boot, Reset) ==="
  for req_mod in \
    CbfsPayloadAssetsDxe \
    NvmExpressDxe \
    SecureBootConfigDxe \
    EnrollDefaultKeys \
    Pkcs7VerifyDxe \
    RngDxe \
    Hash2DxeCrypto \
    DxeImageVerificationLib \
    SecurityStubDxe \
    ResetSystemRuntimeDxe; do
    if ! grep -q "$req_mod" "$EDK2_REPORT"; then
      echo "ERROR: Required EDK2 module '$req_mod' missing from $EDK2_REPORT!" >&2
      exit 1
    fi
  done
  echo "Verified all 10 required EDK2 modules in UEFIPAYLOAD.txt."
fi

if [ -n "$IPXE_EFI_FILE" ]; then
  if [ ! -r "$IPXE_EFI_FILE" ]; then
    echo "ERROR: IPXE_EFI_FILE='$IPXE_EFI_FILE' is missing or unreadable!" >&2
    exit 1
  fi
  echo "Injecting pinned HTTPS iPXE ($IPXE_EFI_FILE) into CBFS as efi/ipxe.efi (LZMA)..."
  ./build/cbfstool build/coreboot.rom add -f "$IPXE_EFI_FILE" -n efi/ipxe.efi -t raw -c lzma
fi

echo "[5/6] Exporting output artifacts -> $OUT_DIR"
OUT_BIOS="$OUT_DIR/supermicro-x9scm-f-coreboot-${RELEASE_TAG}-bios-region.bin"
dd if=build/coreboot.rom of="$OUT_BIOS" bs=1 skip=4194304 count=4194304 status=none
echo "Exported 4 MiB SI_BIOS slice (0x400000..0x7fffff) -> $OUT_BIOS"

if [ "$CI_MODE" = "0" ]; then
  OUT_FULL="$OUT_DIR/supermicro-x9scm-f-coreboot-${RELEASE_TAG}-full.rom"
  cp -f build/coreboot.rom "$OUT_FULL"
  echo "Exported full 8 MiB ROM -> $OUT_FULL"
fi

{
  echo "=== CBFS PRINT (x9scm_f ${RELEASE_TAG} ${MODE_LABEL}) ==="
  ./build/cbfstool build/coreboot.rom print
  echo ""
  echo "=== FMAP LAYOUT ==="
  ./build/cbfstool build/coreboot.rom layout -w
} > "$OUT_DIR/cbfs-layout.txt"

echo "[6/6] Validating CBFS & .config invariants"
CBFS_LIST="$(./build/cbfstool build/coreboot.rom print)"
for entry in fallback/romstage fallback/ramstage fallback/dsdt.aml fallback/payload bootblock; do
  echo "$CBFS_LIST" | grep -q "$entry" || { echo "ERROR: Missing CBFS entry '$entry'" >&2; exit 1; }
done
if [ -n "$IPXE_EFI_FILE" ]; then
  echo "$CBFS_LIST" | grep -q "efi/ipxe.efi" || { echo "ERROR: Missing efi/ipxe.efi in CBFS!" >&2; exit 1; }
fi

echo "ASPM state: $(grep -E "CONFIG_PCIEXP_ASPM" .config || echo unset)"
for sym in \
  CONFIG_RAMINIT_ENABLE_ECC \
  CONFIG_IPMI_KCS \
  CONFIG_ALWAYS_ALLOW_ABOVE_4G_ALLOCATION \
  CONFIG_PCIEXP_SUPPORT_RESIZABLE_BARS \
  CONFIG_ENABLE_VMX \
  CONFIG_SMMSTORE \
  CONFIG_BOOTMEDIA_LOCK_NONE \
  CONFIG_EDK2_HAVE_EFI_SHELL \
  CONFIG_EDK2_PS2_SUPPORT \
  CONFIG_EDK2_USE_LAPIC_TIMER \
  CONFIG_EDK2_SERIAL_SUPPORT; do
  grep -q "^${sym}=y$" .config || { echo "ERROR: Missing ${sym}=y in .config" >&2; exit 1; }
done
echo "Verified .config: ECC=y, IPMI_KCS=y, Above4G=y, ReBar=y, VMX=y, SMMSTORE=y, LockNone=y, EFI_Shell=y, PS2=y, LAPIC=y, Serial=y."

popd >/dev/null
echo "Done ($MODE_LABEL): $OUT_BIOS"
