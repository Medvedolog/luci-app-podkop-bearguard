#!/bin/sh
# Exercise the read-only plan and updater with fixtures; never run router tools.
set -eu
cd "$(dirname "$0")/.."
RPC=root/usr/libexec/rpcd/podkop_bot
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Include the actual production bodies; redirect the only state paths.
sed -n '/^_bg_update_tag()/,/^# Stream the podkop-core/{ /^# Stream the podkop-core/!p; }' "$RPC" |
	sed "s@/usr/share/sing-box-forkop/variant@$TMP/variant@g; s@/tmp/podkop_core_update.lock@$TMP/lock@g" > "$TMP/update"
. "$TMP/update"
case "${0##*/}" in test-provider-update-0203.sh) : ;; *) exit 1 ;; esac

PODKOP_UPDATE_LOG="$TMP/log"
printf 'base\n' > "$TMP/variant"
provider=forkop app=2.0.0 core=1.14.4-r9
core_target=1.14.4-r10 app_minimum=2.0.0 core_minimum=1.14.4-r1
origin=yes manifest=yes
_bg_package_version() {
	case "$1" in forkop) printf '%s\n' "$app";; sing-box-forkop) printf '%s\n' "$core";; podkop-exp)
		[ ! -f "$TMP/installed" ] && printf '0.8.25-r1\n' || printf '0.8.26-r1\n';;
	esac
}
_bg_forkop_origin() { [ "$origin" = yes ]; }
_bg_update_body() {
	case "$1" in
		*/ushan0v/forkop/releases/latest)
			echo '{"tag_name":"2.0.0","assets":[{"name":"release.json","browser_download_url":"https://github.com/ushan0v/forkop/releases/download/2.0.0/release.json"}]}' ;;
		*/ushan0v/forkop/releases/download/2.0.0/release.json)
			jq -cn --arg req "$core_minimum" '{schema:1,name:"forkop",version:"2.0.0",tag:"2.0.0",requires:{"sing-box-forkop":$req}}' ;;
		*/ushan0v/sing-box-forkop/releases/latest)
			[ "$manifest" = yes ] || return 1
			jq -cn --arg v "$core_target" '{tag_name:("v"+$v),assets:[{name:"release.json",browser_download_url:("https://github.com/ushan0v/sing-box-forkop/releases/download/v"+$v+"/release.json")}]}' ;;
		*/ushan0v/sing-box-forkop/releases/download/v*/release.json)
			jq -cn --arg v "$core_target" --arg req "$app_minimum" '{schema:1,name:"sing-box-forkop",version:$v,tag:("v"+$v),requires:{forkop:$req}}' ;;
		*/podkop-experimental/releases/latest) printf '{"tag_name":"%s"}\n' "${tag:-v0.8.26}";;
		*/podkop-experimental/commits/*) echo '{"sha":"1111111111111111111111111111111111111111"}';;
		*) return 1;;
	esac
}
check() { _bg_forkop_plan | jq -e "$1" >/dev/null; }
check '.core_check == "checked" and .core_update and .update_available and (.app_update | not)'
core=1.14.4-r10
check '.core_check == "checked" and (.update_available | not)'
core=1.14.4-r9 manifest=no
check '.core_check == "unknown" and (.update_available | not)'
manifest=yes app_minimum=2.1.0
check '.core_check == "incompatible" and (.update_available | not)'
app_minimum=2.0.0 origin=no
check '.core_check == "manual" and (.update_available | not)'
origin=yes
# Modern paths must never probe the root URLs or replace the resolver.
_pkg_net_check() { touch "$TMP/legacy"; printf 'blocked:'; }
_pkg_disk_check() { touch "$TMP/legacy"; printf '40MB free'; }
_resolv_v4_override() { touch "$TMP/legacy"; }
_resolv_v4_restore() { touch "$TMP/legacy"; }
_bearhole_export_env() { return 1; }
_read_input() { read -r _input; }
_cached_status() { printf '{"podkop_variant":"%s"}\n' "$provider"; }
_podkop_repo_variant() { printf '%s' "$1"; }
_podkop_repo_for() { case "$1" in forkop) printf ushan0v/forkop;; *) printf podkop-net/podkop-experimental;; esac; }
_forkop_v2() { [ "$provider" = forkop ]; }
_json_str() { jq -n --arg val "$1" '$val'; }
_ver_gt() { _bg_update_older "$2" "$1"; }
_core_fetch() {
	printf '%s\n' "$1" >> "$TMP/downloads"
	cat > "$2" <<INSTALLER
#!/bin/sh
printf '%s\n' "\$@" >> "$TMP/args"
[ "\$*" != "--release 0.8.26" ] || touch "$TMP/installed"
exit ${fake_rc:-0}
INSTALLER
	_CORE_FETCH_ROUTE=direct
}
wait_lock() { for t in 1 2 3 4 5; do [ -d "$TMP/lock" ] || return 0; sleep 1; done; return 1; }
mkdir "$TMP/lock"
printf '{}\n' | method_podkop_update_run | jq -e '.reason == "already_running"' >/dev/null
rmdir "$TMP/lock"
fake_rc=7
printf '{}\n' | method_podkop_update_run | jq -e '.started' >/dev/null
wait_lock
grep -Fq '[podkop-update-exit 7]' "$TMP/log"
[ ! -e "$TMP/legacy" ]
provider=podkop-exp tag=v0.8.27
expected='{"release":"v0.8.26","release_sha":"1111111111111111111111111111111111111111"}'
printf '%s\n' "$expected" | method_podkop_update_run | jq -e '.reason == "release_changed"' >/dev/null
! grep -q 'podkop-experimental' "$TMP/downloads"
tag=v0.8.26 fake_rc=0
printf '%s\n' "$expected" | method_podkop_update_run | jq -e '.started' >/dev/null
wait_lock
grep -Fxq 'https://raw.githubusercontent.com/podkop-net/podkop-experimental/1111111111111111111111111111111111111111/install.sh' "$TMP/downloads"
grep -Fxq -- '--release' "$TMP/args"
grep -Fxq '0.8.26' "$TMP/args"
grep -Fq '[podkop-exp installed 0.8.26-r1]' "$TMP/log"
grep -Fq '[podkop-update-exit 0]' "$TMP/log"
[ ! -e "$TMP/legacy" ]
echo '0.20.3 provider release, locking and managed update checks OK'
