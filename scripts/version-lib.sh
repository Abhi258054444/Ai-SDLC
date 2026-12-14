# ai-sdlc shared helpers, sourced by init.sh and doctor.sh (bash 3.2 compatible).

# Line 1 of a plugin-managed rule file; capture 1 = version, 2 = template set.
MANAGED_STAMP_RE='^<!-- ai-sdlc managed rules v([0-9][^ ]*) (android|generic): '

# version_cmp A B: prints -1, 0 or 1 (A older than / equal to / newer than B). Compares numeric
# MAJOR.MINOR.PATCH; a leading "v" and anything from the first "-" on are ignored; missing parts count as 0.
version_cmp() {
  local a="${1#v}" b="${2#v}" i x y
  a="${a%%-*}"; b="${b%%-*}"
  local IFS=.
  # shellcheck disable=SC2206
  local pa=($a) pb=($b)
  for i in 0 1 2; do
    x="${pa[$i]:-0}"; y="${pb[$i]:-0}"
    case "$x" in *[!0-9]*|'') x=0 ;; esac
    case "$y" in *[!0-9]*|'') y=0 ;; esac
    if [ "$((10#$x))" -lt "$((10#$y))" ]; then echo -1; return 0; fi
    if [ "$((10#$x))" -gt "$((10#$y))" ]; then echo 1; return 0; fi
  done
  echo 0
}
