#!/bin/bash
set -euo pipefail

# The x86_64 modules recipes build one evdi release, so every Omarchy kernel
# loads the same module whichever of them is booted.

REPO_ROOT=$(realpath "${BASH_SOURCE[0]%/*}/..")
PKGBUILDS=${1:-"$REPO_ROOT/pkgbuilds"}
RECIPES=(linux-omarchy-modules linux-omarchy-eevdf-modules linux-omarchy-muqss-modules)

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

# Sourcing reads the recipes' variables without running any of their functions.
recipe() {
  (CARCH=x86_64; source "$1/PKGBUILD"; eval "$2")
}

version=$(recipe "$PKGBUILDS/${RECIPES[0]}" 'echo "$_evdiver"')
[[ -n $version ]] || fail "${RECIPES[0]} builds no evdi"

for name in "${RECIPES[@]:1}"; do
  found=$(recipe "$PKGBUILDS/$name" 'echo "$_evdiver"')
  [[ $found == "$version" ]] || fail "$name builds evdi ${found:-nothing}, ${RECIPES[0]} builds $version"
done

# Each kernel's evdi package must pin that kernel, put its module ahead of
# DKMS's for that kernel only, keep evdi-dkms off that kernel only, and hand
# the kernel back to evdi-dkms when it is removed.
for name in "${RECIPES[@]}"; do
  kernel=${name%-modules}
  body=$(recipe "$PKGBUILDS/$name" 'declare -f _package-evdi') ||
    fail "$name has no _package-evdi"
  pin=$(recipe "$PKGBUILDS/$name" "declare -f _package-v4l2loopback | grep -o '\"$kernel=[^\"]*' | head -n1 | tr -d '\"'")
  [[ -n $pin ]] || fail "$name: no sibling kernel pin to compare against"
  grep -qF "\"$pin\"" <<<"$body" || fail "$name: evdi does not pin $pin"
  grep -qF 'override evdi $kver extramodules' <<<"$body" ||
    fail "$name: evdi has no depmod override for its kernel"
  grep -qF 'usr/lib/depmod.d/$_kernel-evdi.conf' <<<"$body" ||
    fail "$name: depmod override is not named after its kernel"
  grep -qF 'BUILD_EXCLUSIVE_KERNEL="^$"' <<<"$body" &&
    grep -qF 'etc/dkms/evdi--$kver.conf' <<<"$body" ||
    fail "$name: evdi does not keep evdi-dkms off its kernel"
  grep -qF 'install=evdi.install' <<<"$body" &&
    grep -q '^post_remove()' "$PKGBUILDS/$name/evdi.install" ||
    fail "$name: evdi does not give its kernel back to evdi-dkms on removal"
done

echo "evdi $version in step across ${#RECIPES[@]} modules recipes"
