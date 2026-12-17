#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

fail() {
    printf '설치 오류: %s\n' "$*" >&2
    exit 1
}

action=${1:-}
usage="사용법: $0 [--check | --package /경로/파일.{zip,dmg} [두 번째 패키지 경로] | --install-dmg /경로/파일.dmg]"
install=false
zip_output=
dmg_output=
case "$action" in
    '') [[ $# -eq 0 ]] || fail "$usage"; install=true ;;
    --check) [[ $# -eq 1 ]] || fail "$usage" ;;
    --package)
        [[ $# -ge 2 && $# -le 3 ]] || fail "$usage"
        shift
        for output in "$@"; do
            case "$output" in
                /*.zip) [[ -z $zip_output ]] || fail "$usage"; zip_output=$output ;;
                /*.dmg) [[ -z $dmg_output ]] || fail "$usage"; dmg_output=$output ;;
                *) fail "$usage" ;;
            esac
            [[ -d $(dirname "$output") && ! -e "$output" && ! -L "$output" ]] || fail "패키지를 저장할 수 없습니다. $output"
        done
        ;;
    --install-dmg)
        [[ $# -eq 2 && $2 == /*.dmg && -f $2 ]] || fail "$usage"
        install=true
        ;;
    *) fail "$usage" ;;
esac
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail 'Apple Silicon Mac에서 실행해 주세요.'
version=$(sw_vers -productVersion)
[[ ${version%%.*} -ge 14 ]] || fail 'macOS 14 이상이 필요합니다.'
xcrun --sdk macosx --find swiftc >/dev/null 2>&1 || fail 'Xcode 또는 Command Line Tools를 설치해 주세요.'

# 배포용 패키지는 Developer ID로 서명하고 Apple 공증을 받아야 Gatekeeper가 DMG를 열어 준다.
# PIECE_SIGN_IDENTITY: 키체인의 "Developer ID Application: …" 인증서 이름 또는 SHA-1
# PIECE_NOTARY_KEY · PIECE_NOTARY_KEY_ID · PIECE_NOTARY_ISSUER: App Store Connect API 키(.p8) 경로, 키 ID, 발급자 ID
sign_identity=${PIECE_SIGN_IDENTITY:-}
notary_key=${PIECE_NOTARY_KEY:-}
notary_key_id=${PIECE_NOTARY_KEY_ID:-}
notary_issuer=${PIECE_NOTARY_ISSUER:-}
notarize=false
if [[ -n $sign_identity || -n $notary_key || -n $notary_key_id || -n $notary_issuer ]]; then
    [[ $action == --package ]] || fail 'Developer ID 서명과 공증은 --package에서만 사용합니다.'
    [[ -n $sign_identity ]] || fail '공증하려면 PIECE_SIGN_IDENTITY도 지정해 주세요.'
fi
if [[ -n $notary_key || -n $notary_key_id || -n $notary_issuer ]]; then
    [[ $notary_key == /*.p8 && -f $notary_key && -n $notary_key_id && -n $notary_issuer ]] ||
        fail 'PIECE_NOTARY_KEY(.p8 절대 경로), PIECE_NOTARY_KEY_ID, PIECE_NOTARY_ISSUER를 모두 지정해 주세요.'
    notarize=true
fi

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
        codesign --verify --strict --deep -R="identifier \"$identifier\"" "$1"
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
if $install && [[ -e "$target" || -L "$target" ]]; then
    check_target
    mode=replace
fi

work_root=${TMPDIR:-/tmp}
if $install; then
    mkdir -p "$applications" || fail '사용자 응용 프로그램 폴더를 만들 수 없습니다.'
    # 앱을 원자적으로 배치하려면 빌드한 번들과 설치 경로가 같은 볼륨에 있어야 한다.
    work_root=$applications
fi
work=$(mktemp -d "$work_root/.piece.XXXXXXXX") || fail '임시 빌드 폴더를 만들 수 없습니다.'
mounted=
cleanup() {
    if [[ -n $mounted ]]; then
        hdiutil detach "$mounted" >/dev/null || return
    fi
    rm -r "$work"
}
trap cleanup EXIT
staged="$work/$app"

build_bundle() {
    check_metadata "$root/Info.plist" || fail 'prototype/Info.plist의 앱 정보를 확인해 주세요.'
    [[ $(plutil -extract LSMinimumSystemVersion raw "$root/Info.plist") == 14.0 ]] ||
        fail 'Info.plist의 최소 macOS 버전은 14.0이어야 합니다.'
    shopt -s nullglob
    local sources=("$root"/Sources/*.swift)
    local core_sources=("$root/../shared/Sources/PeacePieceCore/"*.swift)
    (( ${#sources[@]} && ${#core_sources[@]} )) || fail 'Swift 소스가 없습니다.'

    mkdir -p "$staged/Contents/MacOS" "$staged/Contents/Resources" "$staged/Contents/Helpers"
    cp "$root/Info.plist" "$staged/Contents/Info.plist"
    cp "$root/Resources/AppIcon.icns" "$staged/Contents/Resources/"

    printf '%s 앱을 빌드합니다.\n' "$executable"
    xcrun --sdk macosx swiftc -parse-as-library -whole-module-optimization -target arm64-apple-macosx14.0 \
        -module-name PeacePieceCore -emit-module -emit-module-path "$work/PeacePieceCore.swiftmodule" \
        -emit-object "${core_sources[@]}" -o "$work/PeacePieceCore.o" || fail '공용 모듈 빌드에 실패했습니다.'
    xcrun --sdk macosx swiftc -parse-as-library -whole-module-optimization -target arm64-apple-macosx14.0 \
        -module-name "$executable" -framework AppKit -framework SwiftUI \
        -I "$work" "$work/PeacePieceCore.o" \
        "${sources[@]}" -o "$staged/Contents/MacOS/$executable" || fail 'Swift 빌드에 실패했습니다. 위의 컴파일러 메시지를 확인해 주세요.'
    local helper="$staged/Contents/Helpers/piece-background"
    xcrun --sdk macosx swiftc -parse-as-library -target arm64-apple-macosx14.0 \
        "$root/Background/PieceBackgroundHost.swift" "$root/Sources/PieceRuntimeLibrary.swift" \
        -o "$helper" || fail '백그라운드 실행 도구 빌드에 실패했습니다.'
    local signing=(--force --sign - --timestamp=none)
    if [[ -n $sign_identity ]]; then
        # 공증에는 강화된 런타임이 필요하다. 피스의 ad hoc 서명 dylib을 불러오도록 라이브러리 검증만 끈다.
        signing=(--force --options runtime --timestamp --entitlements "$root/piece.entitlements" --sign "$sign_identity")
    fi
    codesign "${signing[@]}" "$helper" || fail '백그라운드 실행 도구 서명에 실패했습니다.'
    codesign "${signing[@]}" "$staged" || fail '보드 앱 서명에 실패했습니다.'
}

# 공증을 요청하고 Apple이 승인했는지 확인한다. notarytool은 거절돼도 0으로 끝날 수 있다.
notarize_file() {
    printf '공증을 요청합니다: %s\n' "$(basename "$1")"
    xcrun notarytool submit "$1" --key "$notary_key" --key-id "$notary_key_id" --issuer "$notary_issuer" \
        --wait --timeout 30m --output-format json > "$work/notary.json" || fail "공증 요청에 실패했습니다. $(cat "$work/notary.json" 2>/dev/null)"
    [[ $(plutil -extract status raw "$work/notary.json") == Accepted ]] ||
        fail "공증이 승인되지 않았습니다. xcrun notarytool log $(plutil -extract id raw "$work/notary.json") 로 사유를 확인해 주세요."
}

if [[ $action == --install-dmg ]]; then
    hdiutil verify "$2" >/dev/null || fail 'DMG 무결성을 확인할 수 없습니다.'
    mkdir "$work/volume"
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$work/volume" "$2" >/dev/null || fail 'DMG를 마운트할 수 없습니다.'
    mounted="$work/volume"
    [[ -d "$mounted/$app" && ! -L "$mounted/$app" ]] || fail 'DMG 안에서 앱을 찾을 수 없습니다.'
    ditto "$mounted/$app" "$staged" || fail 'DMG에서 앱을 복사할 수 없습니다.'
else
    build_bundle
fi
check_bundle "$staged" || fail '앱의 실행 파일, 번들 정보 또는 서명이 올바르지 않습니다.'
if [[ $action == --check ]]; then
    printf '빌드와 서명 검증을 마쳤습니다.\n'
    exit 0
fi
if [[ $action == --package ]]; then
    if $notarize; then
        ditto -c -k --keepParent "$staged" "$work/notarize.zip" || fail '공증용 ZIP을 만들지 못했습니다.'
        notarize_file "$work/notarize.zip"
        rm "$work/notarize.zip"
        # 업데이트 ZIP과 DMG 모두 공증 티켓을 붙인 앱을 담아 오프라인에서도 Gatekeeper를 통과한다.
        xcrun stapler staple -q "$staged" || fail '앱에 공증 티켓을 붙이지 못했습니다.'
        spctl --assess --type execute "$staged" || fail 'Gatekeeper가 공증한 앱을 거부했습니다.'
    fi
    if [[ -n $zip_output ]]; then
        ditto -c -k --norsrc --keepParent "$staged" "$work/package.zip" || fail '릴리스 ZIP을 만들지 못했습니다.'
    fi
    if [[ -n $dmg_output ]]; then
        mkdir "$work/image"
        mv "$staged" "$work/image/"
        ln -s /Applications "$work/image/Applications"
        hdiutil create -quiet -fs HFS+ -format UDZO -volname 'peace piece' -srcfolder "$work/image" "$work/package.dmg" ||
            fail '릴리스 DMG를 만들지 못했습니다.'
        hdiutil verify "$work/package.dmg" >/dev/null || fail '빌드한 DMG 무결성을 확인할 수 없습니다.'
        if [[ -n $sign_identity ]]; then
            codesign --force --timestamp --sign "$sign_identity" "$work/package.dmg" || fail 'DMG 서명에 실패했습니다.'
        fi
        if $notarize; then
            notarize_file "$work/package.dmg"
            xcrun stapler staple -q "$work/package.dmg" || fail 'DMG에 공증 티켓을 붙이지 못했습니다.'
            spctl --assess --type open --context context:primary-signature "$work/package.dmg" ||
                fail 'Gatekeeper가 공증한 DMG를 거부했습니다.'
        fi
    fi
    save_package() {
        mv -n "$1" "$2" || fail "릴리스 파일을 저장할 수 없습니다. $2"
        [[ ! -e $1 ]] || fail "기존 릴리스 파일이 있습니다. $2"
        printf '패키지 완료: %s\n' "$2"
    }
    [[ -z $zip_output ]] || save_package "$work/package.zip" "$zip_output"
    [[ -z $dmg_output ]] || save_package "$work/package.dmg" "$dmg_output"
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
