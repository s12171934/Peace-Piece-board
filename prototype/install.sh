#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

fail() {
    printf '설치 오류: %s\n' "$*" >&2
    exit 1
}

[[ $# -eq 0 || ( $# -eq 1 && $1 == --check ) ]] || fail "사용법: $0 [--check]"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail 'Apple Silicon Mac에서 실행해 주세요.'
version=$(sw_vers -productVersion)
[[ ${version%%.*} -ge 14 ]] || fail 'macOS 14 이상이 필요합니다.'
xcrun --sdk macosx --find swiftc >/dev/null 2>&1 || fail 'Xcode 또는 Command Line Tools를 설치해 주세요.'

root=$(CDPATH= cd -- "$(dirname "$0")" && pwd -P)
executable='piece'
app="$executable.app"
identifier='dev.macmoduleshell.prototype'
applications="$HOME/Applications"
target="$applications/$app"

check_metadata() {
    plutil -lint -s "$1" &&
        [[ $(plutil -extract CFBundleIdentifier raw "$1") == "$identifier" &&
           $(plutil -extract CFBundleExecutable raw "$1") == "$executable" &&
           $(plutil -extract CFBundlePackageType raw "$1") == APPL ]]
}

check_bundle() {
    [[ -d "$1" && -O "$1" && ! -L "$1" && ! -L "$1/Contents" &&
       -f "$1/Contents/MacOS/$executable" && -x "$1/Contents/MacOS/$executable" ]] &&
        check_metadata "$1/Contents/Info.plist" &&
        codesign --verify --strict -R="identifier \"$identifier\"" "$1"
}

check_target() {
    check_bundle "$target" || fail "기존 항목이 이 프로토타입인지 확인할 수 없어 그대로 둡니다. $target"
    local target_binary pid running_binary
    target_binary="$(cd -- "$target/Contents/MacOS" && pwd -P)/$executable"
    while IFS= read -r pid; do
        running_binary=$(ps -p "$pid" -o comm=) || continue
        if [[ $running_binary == "$target_binary" ]]; then
            fail "실행 중인 $executable 앱을 종료한 뒤 다시 설치해 주세요."
        fi
    done < <(pgrep -u "$(id -u)" -x "$executable" || true)
}

mode=new
if [[ ${1:-} != --check && ( -e "$target" || -L "$target" ) ]]; then
    check_target
    mode=replace
fi

check_metadata "$root/Info.plist" || fail 'prototype/Info.plist의 앱 정보를 확인해 주세요.'
[[ $(plutil -extract LSMinimumSystemVersion raw "$root/Info.plist") == 14.0 ]] ||
    fail 'Info.plist의 최소 macOS 버전은 14.0이어야 합니다.'
shopt -s nullglob
sources=("$root"/Sources/*.swift)
(( ${#sources[@]} )) || fail 'prototype/Sources에 Swift 소스가 없습니다.'

work_root=${TMPDIR:-/tmp}
if [[ ${1:-} != --check ]]; then
    mkdir -p "$applications" || fail '사용자 응용 프로그램 폴더를 만들 수 없습니다.'
    # 앱을 원자적으로 배치하려면 빌드한 번들과 설치 경로가 같은 볼륨에 있어야 한다.
    work_root=$applications
fi
work=$(mktemp -d "$work_root/.piece.XXXXXXXX") || fail '임시 빌드 폴더를 만들 수 없습니다.'
trap 'rm -r "$work"' EXIT
staged="$work/$app"
binary="$staged/Contents/MacOS/$executable"
mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources"
cp "$root/Info.plist" "$staged/Contents/Info.plist"
cp "$root/Resources/AppIcon.icns" "$staged/Contents/Resources/"

printf '%s 앱을 빌드합니다.\n' "$executable"
core_sources=("$root/../shared/Sources/PeacePieceCore/"*.swift)
(( ${#core_sources[@]} )) || fail '공용 모듈 소스가 없습니다.'
xcrun --sdk macosx swiftc -parse-as-library -whole-module-optimization -target arm64-apple-macosx14.0 \
    -module-name PeacePieceCore -emit-module -emit-module-path "$work/PeacePieceCore.swiftmodule" \
    -emit-object "${core_sources[@]}" -o "$work/PeacePieceCore.o" || fail '공용 모듈 빌드에 실패했습니다.'
xcrun --sdk macosx swiftc -parse-as-library -whole-module-optimization -target arm64-apple-macosx14.0 \
    -module-name "$executable" -framework AppKit -framework SwiftUI \
    -I "$work" "$work/PeacePieceCore.o" \
    "${sources[@]}" -o "$binary" || fail 'Swift 빌드에 실패했습니다. 위의 컴파일러 메시지를 확인해 주세요.'
codesign --force --sign - --timestamp=none "$staged" || fail '로컬 서명에 실패했습니다.'
check_bundle "$staged" || fail '빌드한 앱의 실행 파일, 번들 정보 또는 서명이 올바르지 않습니다.'
if [[ ${1:-} == --check ]]; then
    printf '빌드와 서명 검증을 마쳤습니다.\n'
    exit 0
fi

# macOS의 renamex_np로 새 경로는 덮어쓰지 않고, 기존 앱은 한 번에 맞바꾼다.
xcrun --sdk macosx clang -x c - -o "$work/install" <<'C' || fail '앱 교체 도구를 빌드하지 못했습니다.'
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc != 4) return 1;
    unsigned flag = strcmp(argv[1], "replace") == 0 ? RENAME_SWAP : RENAME_EXCL;
    if (renamex_np(argv[2], argv[3], flag) == 0) return 0;
    perror("renamex_np");
    return 1;
}
C
if [[ $mode == replace ]]; then
    check_target
fi
"$work/install" "$mode" "$staged" "$target" || fail "앱을 배치하지 못했습니다. $target"
printf '설치 완료: %s\n' "$target"
