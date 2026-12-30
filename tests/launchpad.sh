#!/usr/bin/env bash
# launchpad init 을 임시 폴더에서 가짜 oci 로 돌려 본다 (OCI 에 연결하지 않는다)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/repo/config" "$t/home/.oci" "$t/bin"
cp "$root/launchpad" "$root"/*.example "$t/repo/"
echo 'parent_ocid: "ocid1.compartment.oc1..parent"' > "$t/repo/config/compartments.yaml"
printf '[DEFAULT]\ntenancy=ocid1.tenancy.oc1..other\nregion=us-ashburn-1\n\n[LAB]\ntenancy = ocid1.tenancy.oc1..lab\nregion=ap-seoul-1\n' > "$t/home/.oci/config"
cat > "$t/bin/oci" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
bucket() { echo "{\"data\":{\"namespace\":\"testns\",\"versioning\":\"${VERSIONING:-Enabled}\",\"public-access-type\":\"NoPublicAccess\",\"compartment-id\":\"ocid1.compartment.oc1..parent\"}}"; }
case "$*" in
  *"compartment get"*) echo '{"data":{"name":"lz-lab","lifecycle-state":"ACTIVE"}}' ;;
  *"region-subscription list"*) echo '{"data":[{"region-name":"ap-seoul-1","is-home-region":false},{"region-name":"ap-tokyo-1","is-home-region":true}]}' ;;
  *"bucket get"*) case "$GET" in ok) bucket ;; *) echo "ServiceError: {\"status\": $GET}" >&2; exit 1 ;; esac ;;
  *"object list"*) echo '{"data":[{"name":"lz/iam.tfstate"}]}' ;;
  *"bucket create"*) bucket ;;
  *) echo "예상 못 한 호출: $*" >&2; exit 2 ;;
esac
STUB
chmod +x "$t/bin/oci"
export CALLS="$t/calls"

# 키 입력. LAB 은 두 번째 프로파일이다
up='\033[A' down='\033[B' LAB='\033[B \n'
# run <입력>   mise 처럼 repo 루트를 PATH 에 넣고 하위 폴더에서 실행한다.  출력은 $t/out, 종료 코드는 rc
run() {
  : > "$CALLS"; rc=0
  printf "$1" | (cd "$t/repo/config" && HOME="$t/home" PATH="$t/bin:$t/repo:$PATH" launchpad init) > "$t/out" 2>&1 || rc=$?
  ! grep -q '[가-힣]' "$t/out" || fail "출력은 모두 영어다"
}
fail() { echo "✗ $1"; cat "$t/out"; exit 1; }
created() { grep -q 'bucket create' "$CALLS"; }
clean() { rm -f "$t/repo/backend.hcl" "$t/repo/terraform.tfvars"; }
none() { [[ ! -e $t/repo/backend.hcl && ! -e $t/repo/terraform.tfvars ]]; }

GET=404; export GET
run "$LAB\n\n$down\n"
[[ $rc == 130 ]] && ! created && none || fail "마지막 확인에서 거절하면 아무것도 바꾸지 않는다"

# Esc 와 Ctrl+C 는 그 단계의 값을 남기고 취소한다
for k in '\033' '\003'; do
  run "$LAB\nmine$k"
  [[ $rc == 130 ]] && none && diff <(tail -5 "$t/out") <(printf '■  Bucket name\n│  mine\n│\n└  Setup cancelled\n\n') || fail "입력 칸에서 취소"
done

# Space 로 고른 뒤 커서를 옮겨도 Enter 는 고른 것을 확정한다
run "$down $up\nbad-ocid\n\n\n\n"
[[ $rc == 0 ]] && created || fail "없는 버킷은 새로 만든다"
grep -q -- '--profile LAB --region ap-seoul-1 os bucket create --compartment-id ocid1.compartment.oc1..parent --name lz-lab-tfstate --versioning Enabled --public-access-type NoPublicAccess' "$CALLS" || fail "버킷 생성 인자"
diff <(grep -v '^#' "$t/repo/backend.hcl") - <<'WANT' || fail "backend.hcl"
bucket              = "lz-lab-tfstate"
namespace           = "testns"
region              = "ap-seoul-1"
config_file_profile = "LAB"
WANT
diff <(grep -Ev '^(#|$)' "$t/repo/terraform.tfvars") - <<'WANT' || fail "terraform.tfvars"
tenancy_ocid       = "ocid1.tenancy.oc1..lab"
region             = "ap-seoul-1"
home_region        = "ap-tokyo-1"
oci_auth           = "ApiKey"
oci_config_profile = "LAB"
state_bucket    = "lz-lab-tfstate"
state_namespace = "testns"
WANT

echo keep > "$t/repo/backend.hcl"
run '\n'
[[ $rc == 130 && $(cat "$t/repo/backend.hcl") == keep && ! -s $CALLS ]] || fail "덮어쓰기를 거절하면 그대로 둔다"
clean

GET=ok run "$LAB\nmine\n\n"
[[ $rc == 130 ]] && none || fail "state 가 있는 버킷은 Enter 만으로 넘어가지 않는다"
GET=ok run "$down\n\nmine\n$up\n"
[[ $rc == 0 ]] && ! created && grep -q 'Bucket already holds state: lz/iam.tfstate' "$t/out" && grep -q '"mine"' "$t/repo/backend.hcl" || fail "있는 버킷은 재사용하고 state 가 있으면 알린다"
clean

VERSIONING=Disabled GET=ok run "$LAB\n\n\n"
[[ $rc == 1 ]] && grep -q 'Versioning is off' "$t/out" && none || fail "Versioning 이 꺼진 버킷은 거부한다"

GET=500 run "$LAB\n\n\n"
[[ $rc == 1 ]] && grep -q 'Could not read the bucket' "$t/out" && ! created && none || fail "404 가 아닌 오류에서는 만들지 않는다"

echo "✓ launchpad init"
