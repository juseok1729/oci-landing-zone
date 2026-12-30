#!/bin/sh
# curl -fsSL https://raw.githubusercontent.com/juseok1729/oci-landing-zone/main/install.sh | sh
#   mise 가 없으면 설치하고, 현재 폴더에 repo 를 clone 한 뒤 mise trust 까지 한다. 다시 실행해도 된다 (이미 된 단계는 건너뛴다).
set -eu
repo="${LZ_REPO:-https://github.com/juseok1729/oci-landing-zone.git}" # LZ_REPO 는 테스트용
dir=oci-landing-zone

say() { printf '● %s\n' "$1"; }
die() { printf '■ %s\n' "$1" >&2; exit 1; }

# 받다가 끊긴 스크립트가 반만 실행되지 않게 전부 함수에 넣고 마지막 줄에서 부른다
main() {
  command -v git >/dev/null || die "git is not installed"

  mise=$(command -v mise || true)
  local_mise="${MISE_INSTALL_PATH:-$HOME/.local/bin/mise}"
  if [ -z "$mise" ] && [ -x "$local_mise" ]; then mise=$local_mise; fi
  if [ -n "$mise" ]; then
    say "mise is already installed"
  else
    # 셸별 공식 설치 스크립트는 셸 설정 파일에 활성화 줄도 넣는다 (없으면 launchpad 가 PATH 에 잡히지 않는다)
    case "${SHELL##*/}" in
      zsh | bash | fish) url="https://mise.run/${SHELL##*/}" ;;
      *) url=https://mise.run ;;
    esac
    curl -fsSL "$url" | sh
    mise=$local_mise
    [ -x "$mise" ] || die "Could not install mise. See https://mise.jdx.dev/installing-mise.html"
    say "Installed mise"
  fi

  if [ -d "$dir/.git" ] && [ -x "$dir/launchpad" ]; then
    say "$dir already exists, skipping clone"
  else
    git clone "$repo" "$dir"
    say "Cloned $dir"
  fi

  "$mise" trust "$dir/mise.toml"
  say "Trusted $dir/mise.toml"

  echo
  if [ -n "${MISE_SHELL:-}" ]; then # 이 셸에서 mise 가 이미 켜져 있다
    echo "Next: cd $dir && launchpad init"
  else
    echo "Next: cd $dir && ./launchpad init"
    echo "      (in a new terminal, plain 'launchpad init' works too)"
  fi
}
main
