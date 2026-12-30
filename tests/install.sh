#!/usr/bin/env bash
# install.sh 를 임시 폴더에서 가짜 mise, curl 과 로컬 repo 로 돌려 본다 (인터넷과 셸 설정을 건드리지 않는다)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/src" "$t/fake" "$t/curl"
cp "$root/launchpad" "$root/mise.toml" "$t/src/"
git -C "$t/src" init -q && git -C "$t/src" add . && git -C "$t/src" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm t
printf '#!/bin/sh\necho "mise $*" >> "$CALLS"\n' > "$t/fake/mise"
cat > "$t/curl/curl" <<'STUB'
#!/bin/sh
echo "curl $*" >> "$CALLS"
[ -z "${CURL_FAIL:-}" ] || exit 22
echo 'mkdir -p "$HOME/.local/bin" && cp "$FAKE_MISE" "$HOME/.local/bin/mise"'
STUB
chmod +x "$t/fake/mise" "$t/curl/curl"
export CALLS="$t/calls" FAKE_MISE="$t/fake/mise"
unset MISE_SHELL MISE_INSTALL_PATH

# run <작업 폴더> <PATH 앞에 넣을 폴더>   curl | sh 처럼 stdin 으로 실행한다
run() {
  mkdir -p "$t/$1/home"; : > "$CALLS"; rc=0
  (cd "$t/$1" && HOME="$t/$1/home" SHELL=/bin/zsh LZ_REPO="$t/src" PATH="$2:/usr/bin:/bin" sh < "$root/install.sh") > "$t/out" 2>&1 || rc=$?
}
fail() { echo "✗ $1"; cat "$t/out" "$CALLS"; exit 1; }

run a "$t/fake:$t/curl"
[[ $rc == 0 && -x $t/a/oci-landing-zone/launchpad && $(cat "$CALLS") == "mise trust oci-landing-zone/mise.toml" ]] || fail "mise 가 있으면 설치하지 않고 clone, trust 만 한다"
run a "$t/fake:$t/curl"
[[ $rc == 0 ]] && grep -q 'skipping clone' "$t/out" || fail "다시 실행해도 된다"

run b "$t/curl"
[[ $rc == 0 && $(cat "$CALLS") == $'curl -fsSL https://mise.run/zsh\nmise trust oci-landing-zone/mise.toml' ]] || fail "mise 가 없으면 셸에 맞는 공식 스크립트로 설치한다"

CURL_FAIL=1 run c "$t/curl"
[[ $rc == 1 && ! -e $t/c/oci-landing-zone ]] || fail "mise 설치에 실패하면 멈춘다"

mkdir -p "$t/d/oci-landing-zone"; echo mine > "$t/d/oci-landing-zone/file"
run d "$t/fake"
[[ $rc != 0 && ! -s $CALLS && $(cat "$t/d/oci-landing-zone/file") == mine ]] || fail "이름만 같은 폴더는 건드리지도 신뢰하지도 않는다"
echo "✓ install.sh"
