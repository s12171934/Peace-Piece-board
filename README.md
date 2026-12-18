# peace piece

peace piece의 공용 창을 **보드**, 개별 기능을 **피스**라고 부른다. 보드는 내장 피스 없이 시작하며, 둘러보기에서 피스 저장소를 등록할 수 있다.

## 네이티브 프로토타입 설치와 사용

현재 프로토타입은 Swift와 AppKit으로 앱을 실행하고 SwiftUI로 화면을 구성한다. macOS 14 이상인 Apple Silicon Mac에서 Xcode 또는 Command Line Tools가 필요하다. 저장소 루트에서 다음 명령을 실행하면 외부 라이브러리 없이 앱을 빌드하고 로컬 서명(ad hoc)을 거쳐 설치한 뒤 실행한다.

```sh
./prototype/install.sh && open "$HOME/Applications/piece.app"
```

재설치할 때는 앱을 먼저 종료한다. 설치 없이 빌드와 서명만 검증하려면 `./prototype/install.sh --check`를 실행한다.

- **설정 → 보드 설정**에서 설치한 보드 버전을 확인한다. **보드 업데이트 확인**으로 GitHub 릴리스에서 더 높은 버전을 확인한다. **보드 자동 업데이트**를 켜면 앱을 열 때와 실행 중 1시간마다 확인하고, 내려받아 검증한 새 앱을 정상 종료할 때 적용한다. 수동으로 받아 즉시 **설치 및 재실행**할 수도 있다.
- 비공개 GitHub 저장소를 등록했다면 **둘러보기 → 저장소 접근**에서 해당 저장소의 **Contents 읽기 권한**이 있는 토큰을 저장한 뒤 검증한다. 토큰은 Mac 키체인에 저장한다. [GitHub 토큰 발급](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens)
- **둘러보기**에서 피스의 HTTP(S) Git 저장소 주소를 입력해 **피스 등록**을 누른다. **검증**은 원격 기본 브랜치의 [피스 선언](docs/module-contract.md#피스-저장소-선언)과 진입 파일을 확인한다. **설치**는 모듈이 GitHub 릴리스로 배포한 실행 파일을 받아 검사한다. 릴리스가 없거나 받지 못하면 검증한 소스를 Cargo로 빌드하며, 이때만 Rust와 Cargo가 필요하다([실행 파일 배포](docs/module-contract.md#실행-파일-배포)).
- **홈**에서 설치한 피스를 **켜기**로 사용 가능하게 한 뒤 **열기**를 누른다. **끄기**를 누르면 사용을 중지하고 사이드바에서 숨긴다. 다른 피스나 홈·설정으로 옮겨도 열었던 피스는 종료되지 않고 숨겨지며, 다시 열면 작업하던 상태 그대로 이어진다. 피스 헤더의 **닫기**를 눌러야 종료된다. 피스는 보드의 [실행 인터페이스](docs/module-contract.md#피스-실행-인터페이스)에 맞는 실행 파일을 제공한다.
- [백그라운드 실행](docs/module-contract.md#백그라운드-실행)을 지원하는 피스는 보드 창을 닫거나 앱을 종료해도 작업을 계속한다. **설치 및 재실행**이나 종료 시 자동 업데이트 중에도 작업이 이어진다. 피스의 **끄기**, **설치 해제**, macOS 로그아웃은 백그라운드 프로세스를 종료한다.
- **업데이트 확인**은 원격 기본 브랜치의 `piece.json` 버전을 읽는다. 설치 버전보다 높은 버전이 있으면 **업데이트**로 같은 검증·설치 절차를 실행한다. **설정 → 피스 자동 업데이트**를 켜면 앱 시작 시와 실행 중 1시간마다 확인하고, 열린 피스는 닫힌 뒤 업데이트한다. 백그라운드에서 실행 중인 피스를 업데이트할 때는 보드가 작업을 잠시 멈추고, 설치가 끝나면 다시 시작한다.
- **설치 해제**는 `~/Library/Application Support/peace piece/Pieces/`에 있는 해당 패키지를 제거한다. 피스 데이터와 설정은 다시 설치할 때 사용한다. 설치 해제한 피스는 **둘러보기 → 등록 해제**로 주소도 제거할 수 있다.
- **설정**을 열면 **보드 설정**에서 사이드바 순서와 화면 모드(시스템·밝게·어둡게)를 바꿀 수 있다. 프리셋을 고르거나 바탕·보조·강조 색을 조정하면 현재 밝기에 적용된다. **기본**은 현재 밝기의 색상을 초기화한다.
- 창 헤더의 사이드바 버튼, **보기 → 사이드바 접기**, ⌃⌘S로 사이드바를 아이콘만 있는 좁은 막대로 접거나 펼친다. 접으면 남는 폭을 열린 피스에 준다.

등록한 저장소, 사이드바 순서와 접힘 상태, 화면 모드와 밝기별 색상은 이 Mac에 저장된다.

### macOS 보드 릴리스

`prototype/Info.plist`의 앱 버전과 같은 `v<버전>` 태그를 올리면 [보드 릴리스 워크플로](.github/workflows/shell-release.yml)가 같은 앱 번들로 설치용 `peace-piece-<버전>-apple-silicon.dmg`와 업데이트용 `peace-piece-macos-arm64.zip`을 만들어 GitHub 릴리스에 추가한다. 보드는 ZIP을 받을 때 GitHub가 기록한 SHA-256과 앱 번들의 서명·ID·버전·아키텍처를 검사한다. [GitHub 릴리스 자산](https://docs.github.com/en/rest/releases/assets)

```sh
version=$(plutil -extract CFBundleShortVersionString raw prototype/Info.plist)
./prototype/install.sh --package "/tmp/peace-piece-$version-apple-silicon.dmg" /tmp/peace-piece-macos-arm64.zip
```

릴리스 워크플로는 앱과 DMG를 Developer ID로 서명하고 Apple 공증을 받은 뒤 공증 티켓을 붙인다. 공증 없이 ad hoc 서명만 한 DMG는 브라우저로 받으면 Gatekeeper가 열지 않는다. 저장소의 Actions secrets에 다음 값이 없으면 릴리스가 실패한다. [macOS 공증](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

| secret | 값 |
| --- | --- |
| `MACOS_DEVELOPER_ID_P12` | Developer ID Application 인증서와 개인 키를 내보낸 .p12의 base64 |
| `MACOS_DEVELOPER_ID_P12_PASSWORD` | .p12 암호 |
| `MACOS_NOTARY_API_KEY` | App Store Connect API 키(.p8) 파일 내용 |
| `MACOS_NOTARY_KEY_ID` | API 키 ID |
| `MACOS_NOTARY_ISSUER_ID` | API 키 발급자 ID |

로컬에서 같은 패키지를 만들려면 `PIECE_SIGN_IDENTITY`(키체인의 Developer ID 인증서 이름)와 `PIECE_NOTARY_KEY`(.p8 절대 경로) · `PIECE_NOTARY_KEY_ID` · `PIECE_NOTARY_ISSUER`를 지정해 `--package`를 실행한다. 지정하지 않으면 ad hoc 서명 패키지를 만든다. 강화된 런타임에서도 피스의 ad hoc 서명 `piece-runtime.dylib`을 불러오도록 [`prototype/piece.entitlements`](prototype/piece.entitlements)는 라이브러리 검증만 끈다. Developer ID로 서명한 보드는 같은 팀이 서명한 업데이트만 받는다.

DMG를 열어 `piece.app`을 응용 프로그램 폴더에 복사한다. 이 프로토타입을 `~/Applications`에 설치했다면 보드를 종료하고 `./prototype/install.sh --install-dmg /절대/경로/파일.dmg`으로 DMG의 앱을 검증해 기존 위치에 설치할 수 있다.

## 장기 설계

Rust와 AppKit을 사용하고 Cargo 빌드에 포함된 모듈을 앱 시작 시 등록할 계획이다. 셸은 앱 실행, 메뉴 막대, 공용 창, 전역 단축키를 관리한다. 모듈은 기능별 상태, 설정, 화면과 입력 처리를 담당한다.

## 통합 후보인 독립 프로토타입

- 전역 단축키에 따른 받아쓰기와 키보드 입력 전환을 검증한다. [mac-dictation-toggle](https://github.com/s12171934/mac-dictation-toggle)
- 지정 입력에 따른 창 내부 화면 전환을 검증한다. [mac-input-scenes](https://github.com/s12171934/mac-input-scenes)

## 설계 초안 살펴보기

저장소를 내려받아 [오프라인 설계 개요](docs/design-overview.html)를 브라우저로 열면 인터넷 연결 없이 모든 그림을 볼 수 있다. 좁은 화면에서는 **원본 크기로 보기**를 선택해 큰 그림을 좌우로 탐색할 수 있다.

[통합 설계 와이어프레임](docs/shell-wireframe.html)은 씬과 받아쓰기를 연결할 때의 동작을 브라우저에서 시뮬레이션한다. 씬에서 초안을 쓰고 **녹음 시작**과 **텍스트 입력**을 차례로 눌러 각 패널이 열릴 때의 포커스를 확인할 수 있다.

GitHub에서 그림과 세부 설계를 함께 보려면 아래 Markdown 원문을 연다.

| 설계 문서 | 주요 내용 |
| --- | --- |
| [셸 아키텍처](docs/architecture.md) | 셸 공용 데이터와 저장 수명, 모듈 등록·설치·활성화, 실행 구조와 Rust trait의 관계 |
| [모듈 등록 계약](docs/module-contract.md) | 호출 인터페이스, 활성화와 해제, 명령과 비동기 결과의 처리 순서 |
| [공통 디자인](docs/design-system.md) | 공용 창과 보조 패널의 배치, 공용 컴포넌트, 포커스와 접근성 규칙 |
| [아이폰 보드와 피스 설계](docs/ios-piece-design.md) | 웹 피스 설치와 버전 관리, 네이티브 UI·기능, App Store 심사 범위 |
