# peace piece 모듈 등록 계약

> **등록한 피스는 둘러보기에, 설치한 피스는 홈에 나타난다.** 홈에서 피스를 열면 모듈이 제공한 화면을 보드에 장착한다.

[셸 아키텍처](architecture.md) · [공통 디자인](design-system.md) · [사이드바와 설정](#사이드바와-설정) · [수명 주기](#수명-주기) · [명령 전달](#명령-전달) · [화면 갱신](#화면-갱신) · [구현 통과 기준](#구현-통과-기준)

아이폰에서의 피스 설치와 네이티브 UI 연동은 별도 설계 초안에서 다룬다. [아이폰 보드와 피스 설계](ios-piece-design.md)

## 현재 동작과 통합 범위

**현재 셸**은 SwiftUI와 AppKit으로 만든 보드다. 둘러보기에서 등록한 피스는 저장소 주소로 관리한다. `ShellStore`는 현재 화면을 메모리에 두고 등록한 주소, 사이드바 순서, 화면 모드, 밝기별 색상을 로컬에 저장한다.

### 피스 저장소 선언

기본 브랜치의 저장소 루트에 `piece.json`을 둔다. `entryPoint`는 같은 커밋에서 Git이 추적하는 일반 파일이어야 한다.

```json
{
  "schemaVersion": 1,
  "id": "example-piece",
  "title": "예시 피스",
  "version": "0.0.1",
  "entryPoint": "src/lib.rs",
  "runtimeRelease": { "asset": "piece-runtime.dylib" },
  "runtimeBuild": { "manifestPath": "Cargo.toml" }
}
```

`schemaVersion`은 선언 형식의 버전이다. 현재 지원 값은 `1`이다. `id`는 소문자 영문 또는 숫자로 시작하며 소문자 영문, 숫자, 점, 밑줄, 하이픈을 포함할 수 있다. 길이는 최대 128자다. `title`은 홈에 표시하는 이름이다. `version`은 `0.0.0` 형식의 피스 버전이다. `entryPoint`와 `runtimeBuild.manifestPath`는 저장소 루트 기준 상대 경로다. `runtimeRelease`와 `runtimeBuild` 중 하나 이상을 선언해야 한다([실행 파일 배포](#실행-파일-배포)).

#### 사이드바와 피스 설정

`piece.json`의 선택 필드 `presentation`으로 사이드바와 스위치 설정을 선언한다. 이미 설치한 버전은 같은 커밋의 실행 파일 옆에 동일한 형식의 `presentation.json`을 제공할 수 있다.

```json
{
  "sidebar": { "icon": "doc.text.magnifyingglass", "visibleByDefault": true },
  "settings": [{ "key": "showDetails", "title": "상세 표시", "defaultValue": true }]
}
```

`sidebar`를 선언한 설치 피스에만 **사이드바에 표시** 스위치가 생긴다. `icon`은 SF Symbols 이름이며 `visibleByDefault`의 기본값은 `true`다. 보드는 설치 피스의 `settings`를 **피스 설정**에 모아 표시한다. 각 스위치 값은 모듈 데이터 폴더의 `settings/modules/<id>/<key>`에 `true` 또는 `false`로 저장한다. 모듈의 설정 코드와 보드는 이 파일을 함께 사용한다.

**검증**은 [원격 `HEAD`가 가리키는 브랜치](https://git-scm.com/docs/git-clone#Documentation/git-clone.txt---single-branch)의 커밋을 가져와 선언과 진입 파일, 런타임용 `Cargo.toml`을 검사한다. **설치** 시 기본 브랜치가 그 커밋을 계속 가리키는지 확인한다. 셸은 소스를 임시 폴더에 풀어 Cargo의 `cdylib` 선언과 `Cargo.lock`을 확인하고, `cargo check --locked`를 통과한 소스를 `cargo build --locked --release`로 빌드한다. 성공한 실행 파일에 로컬 서명을 적용하고 공용 런타임 심볼을 확인한 뒤 설치를 완료한다. [Cargo 코드 검사](https://doc.rust-lang.org/cargo/commands/cargo-check.html) · [Cargo 빌드](https://doc.rust-lang.org/cargo/commands/cargo-build.html)

#### 업데이트와 설치 해제

**업데이트 확인**은 원격 기본 브랜치의 `piece.json`에서 버전을 읽는다. 세 숫자를 앞에서부터 비교해 원격 버전이 더 높을 때만 업데이트할 수 있다. 이전 버전의 설치 기록과 소스에 모두 버전이 비어 있으면 `0.0.0`을 기준으로 삼는다. **업데이트**는 검증한 커밋을 다시 확인하고 설치와 같은 순서로 실행 파일을 준비한 뒤 설치 폴더를 교체한다. 검증 또는 실행 파일 준비가 실패하면 기존 설치를 유지한다.

**피스 자동 업데이트**는 앱을 열 때와 실행 중 1시간마다 같은 절차를 수행한다. 화면에 보이는 피스는 다른 화면으로 옮기거나 닫은 뒤 적용하고, 열어 둔 채 숨긴 피스는 닫고 적용한다. **설치 해제**는 설치 패키지를 제거하며 별도 데이터 폴더의 설정과 작업 데이터를 보존한다. 설치 상태가 없는 피스는 **등록 해제**로 둘러보기에서 뺄 수 있다.

새로 설치한 피스는 **꺼짐**으로 시작한다. **끄기**는 열린 피스를 닫고 사이드바 항목을 숨긴다. 이전 앱 버전에서 설치한 피스는 첫 갱신 시 **켜짐**으로 표시된다.

### 실행 파일 배포

모듈은 실행 파일을 직접 빌드해 GitHub 릴리스로 배포한다. 보드는 이를 내려받아 설치하므로 설치하는 Mac에 Rust나 Cargo가 필요 없다. 소스 빌드는 모듈이 릴리스를 올리지 못했을 때를 위한 우회로로 남긴다. 모듈은 두 선언을 함께 유지한다.

| 선언 | 보드가 하는 일 |
| --- | --- |
| `runtimeRelease.asset` | `.dylib`로 끝나는 파일 이름이다. `version`이 필요하다. 보드는 `github.com` 저장소의 `v<version>` 태그 릴리스에서 이 이름의 자산을 HTTPS로 받는다. 크기(최대 128MB)와 GitHub가 기록한 SHA-256을 확인하고 이 Mac에서 다시 로컬 서명한다. |
| `runtimeBuild.manifestPath` | Apple Silicon용 macOS `cdylib`를 선언한 `Cargo.toml`이다. 릴리스를 선언하지 않았거나 받지 못하면(릴리스·자산 없음, 체크섬 불일치, 실행 인터페이스 불일치, 네트워크 오류) 보드가 검증한 커밋의 소스를 Cargo로 빌드한다. 이 경우에만 Rust와 Cargo가 필요하다. |

두 경로 모두 결과물을 같은 기준으로 검사한다. 로컬 서명이 유효하고, `arm64` 아키텍처를 포함하며, 필수 함수 `version`·`id`·`start`·`view`·`stop`을 내보내야 한다. 둘 다 실패하면 두 실패 이유를 함께 표시하고 기존 설치를 유지한다. 홈의 피스 정보에는 실행 파일을 어느 경로로 준비했는지(**릴리스**·**소스 빌드**) 표시한다.

릴리스는 [`templates/piece-release.yml`](../templates/piece-release.yml)을 모듈 저장소의 `.github/workflows/`에 복사해 만든다. `piece.json`의 `version`을 올린 커밋에 같은 값의 태그(`v0.0.5`)를 붙여 push하면, 워크플로가 태그와 버전이 같은지 확인한다. 이어서 macOS 러너에서 `cargo build --locked --release`로 빌드하고 필수 함수를 검사한 뒤 `runtimeRelease.asset` 이름으로 릴리스에 올린다. 보드는 기본 브랜치의 `piece.json`이 가리키는 버전의 릴리스를 받으므로, 버전을 올렸다면 태그 릴리스가 올라간 뒤에 업데이트를 확인해야 한다. 그전에 업데이트하면 소스 빌드로 대신한다.

### 피스 실행 인터페이스

모듈 저장소는 런타임 소스, Cargo 선언, 잠금 파일을 관리한다. 보드는 받거나 빌드한 실행 파일을 `~/Library/Application Support/peace piece/Pieces/<id>/runtime/<commit>/piece-runtime.dylib`에, 검증된 소스는 같은 설치 폴더의 `source.tar`에 저장한다. 홈에서 피스를 열 때는 설치한 커밋의 실행 파일을 장착한다.

```c
#include <stdint.h>

uint32_t peace_piece_runtime_version(void);
const char *peace_piece_runtime_id(void);
uint64_t peace_piece_runtime_start(const char *data_directory);
void *peace_piece_runtime_view(uint64_t session);
void *peace_piece_runtime_settings_view(uint64_t session);
void peace_piece_runtime_stop(uint64_t session);
void peace_piece_runtime_update_theme(uint64_t session, const char *json);
```

| 함수 | 계약 |
| --- | --- |
| `version`, `id` | 인터페이스 버전 `1`과 `piece.json`의 `id`를 반환한다. ID는 실행 파일이 소유하는 종료 문자가 있는 UTF-8 문자열이다. |
| `start` | 보드가 준비한 모듈 전용 데이터 폴더를 받고 세션을 시작한다. 입력 경로는 호출 중 빌리며, 실패 시 `0`을 반환한다. |
| `view` | 보드 본문에 장착할 `NSView`를 반환한다. 모듈은 세션을 끝낼 때까지 뷰를 소유한다. 실패 시 널 포인터를 반환한다. |
| `settings_view` | 최상위 매니페스트 필드 `"runtimeSettings": true`를 선언한 피스가 제공한다. 보드의 피스 설정에 장착할 별도의 `NSView`를 반환한다. 뷰의 소유권과 실패 시 반환값은 `view`와 같다. 피스가 꺼져 있어도 보드의 설정에서 모듈 설정을 바로 사용할 수 있다. 보드는 열려 있는 피스의 세션을 재사용하고, 설정용 세션은 설정 영역이 사라질 때 종료한다. 설정 영역에서 피스를 열면 설정용 세션을 본문에서 이어서 쓴다. |
| `stop` | 세션의 입력과 비동기 결과 전달을 끊고 뷰와 작업 자원을 정리한다. |
| `update_theme` | 선택 함수다. 화면을 장착하거나 적용 팔레트가 바뀌면 보드의 현재 테마를 UTF-8 JSON으로 전달한다. 문자열의 수명은 호출이 끝날 때까지다. |

호출은 모두 macOS 메인 스레드에서 이뤄진다. 보드는 홈에서 사용자가 **열기**를 누르면 실행 파일을 같은 프로세스에 로드하고, `NSViewRepresentable`로 모듈의 뷰를 장착한다. 다른 피스나 홈·둘러보기·설정으로 옮겨도 세션을 종료하지 않고 뷰만 떼어 두었다가, 다시 열면 같은 세션의 뷰를 다시 장착해 작업 상태를 이어 간다. 피스 헤더의 **닫기**, **끄기**, 피스 업데이트·설치 해제, 보드 종료 때 `stop`을 호출한다. 자동 업데이트는 화면에 보이는 피스만 기다리고, 숨겨 둔 피스는 닫은 뒤 적용한다. 모듈 데이터 폴더는 `~/Library/Application Support/peace piece/Piece Data/<id>/`다. 파일 선택, 기능 상태, 모듈 전용 UI는 각 피스가 관리한다. [AppKit 뷰의 SwiftUI 통합](https://developer.apple.com/documentation/swiftui/nsviewrepresentable)

테마에는 `appearance`(`light`·`dark`), `background`(바탕), `secondary`(보조), `accent`(강조)가 들어간다. 색상값은 `#RRGGBB` 형식이다.

#### 백그라운드 실행

`piece.json`의 최상위에 `"runtimeBackground": true`를 선언하려면 기존 런타임 함수에 다음 두 함수를 추가한다. 인터페이스 버전은 `1`이다.

```c
uint64_t peace_piece_runtime_background_start(const char *data_directory);
void peace_piece_runtime_background_stop(uint64_t session);
// Optional UI entry point for boards that run the background service.
uint64_t peace_piece_runtime_client_start(const char *data_directory);
```

피스를 켜면 보드가 현재 macOS 사용자 세션에 launchd 서비스를 등록한다. 해당 서비스는 앱 번들 밖의 실행 도구에서 설치된 피스의 dylib를 열고 메인 스레드에서 `background_start`를 호출한다. 경로는 UI 세션과 같은 데이터 폴더이며 호출 중에만 빌린다. 시작에 실패하면 `0`을 반환한다. 성공 후에도 실행 도구의 메인 런 루프가 계속 돈다. 보드의 종료·재실행·앱 번들 교체 중에는 기존 서비스가 계속 실행된다. [Apple launchd 가이드](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html)

피스는 진행 중인 백그라운드 작업과 실행 상태를 서비스에서 관리하고, 보드가 다시 열릴 때 UI 세션이 로컬 통신을 통해 기존 작업에 연결되도록 구현한다. `client_start`를 제공하면 백그라운드 실행을 지원하는 보드는 이 함수로 UI 세션을 시작한다. 이전 보드는 기존 `start`를 호출한다. 두 진입점은 같은 `view`, `settings_view`, `stop` 인터페이스를 사용한다.

화면의 `stop`은 화면 세션을 정리한다. **끄기**, **설치 해제**, macOS 로그아웃은 서비스를 종료하며, 실행 도구는 SIGTERM을 받으면 메인 스레드에서 `background_stop`을 호출한다. 보드를 다시 열면 켜져 있는 피스의 서비스를 등록하고, 이미 등록된 서비스는 계속 사용한다. 피스 자체를 업데이트할 때 보드는 서비스를 종료한 뒤 프로그램을 교체하고, 피스가 켜져 있으면 새 버전의 서비스를 시작한다. 설치에 실패하면 켜져 있던 피스의 기존 버전 서비스를 다시 시작한다.

#### 표면 크기

피스 표면의 최소 크기는 별도 선언 없이 `view`가 반환한 뷰의 오토레이아웃 제약으로 정한다. 보드는 뷰를 감싸는 컨테이너에 네 변을 맞춰 붙이므로 `translatesAutoresizingMaskIntoConstraints`를 `false`로 바꾼다. 장착할 때와 레이아웃 때마다 `fittingSize`를 재서 표면의 최소 크기로 삼는다. 보드는 이 값에 사이드바(펼침 196pt, 접힘 56pt)와 피스 머리글을 더해 창의 최소 크기로 쓴다. 창이 더 작으면 피스를 열 때 창을 키우고, 그보다 작게 줄이지 못하게 한다. 피스를 닫으면 보드 자체 최소 크기(780×540)로 돌아간다.

| 피스가 지킬 것 | 이유 |
| --- | --- |
| 최소 크기는 필수(`required`) 제약으로만 표현한다. 내부 고정 프레임이나 `autoresizingMask`에 기대지 않는다. | `fittingSize`는 제약만 본다. 제약 밖의 최소값은 보드가 알 수 없어 피스가 찌그러진다. |
| 최소 폭은 764pt, 최소 높이는 572pt 이하로 둔다. | 기본 창(960×680)에서 창 헤더, 펼친 사이드바 196pt, 피스 머리글을 빼고 남는 크기다(실측). 넘으면 피스를 열 때 창이 커진다. |
| 최소 크기보다 큰 공간에서는 어떤 크기든 배치가 깨지지 않게 한다. 패널 접기 등으로 최소 크기가 바뀌면 다시 레이아웃을 요청한다(`needsLayout`). | 보드는 남는 공간을 모두 피스에 준다. 바뀐 최소 크기는 다음 레이아웃에서 다시 잰다. |
| 저장할 패널 폭·접힘 상태는 사용자가 바꾼 값만 저장한다. 보드가 창을 키우거나 줄이며 생긴 중간 폭은 저장하지 않는다. | 장착 직후 레이아웃 폭이 복원값을 덮어쓰지 않게 한다. |

### 통합 후보

아래 표는 장기 통합 후보인 두 독립 앱을 다룬다.

| 독립 프로토타입에서 확인한 코드 | 통합할 때 바뀌는 부분 |
| --- | --- |
| [mac-dictation-toggle](https://github.com/s12171934/mac-dictation-toggle)의 `macos/gesture.rs`와 `macos.rs`는 ⌃⇧Space를 길게 누르면 녹음하고 떼면 종료한다. 짧게 두 번 누르거나 마이크를 쓸 수 없으면 텍스트 입력을 연다. | 셸이 누름·뗌을 전달하고 모듈이 길이와 횟수를 해석한다. 녹음 표시와 텍스트 입력은 별도 패널을 쓴다. 오류만으로 입력 포커스를 가져오지 않는다. |
| [mac-input-scenes](https://github.com/s12171934/mac-input-scenes)의 `src/main.rs`, `shortcuts.rs`, `command.rs`는 독립 `eframe` 창에서 초안과 화면을 관리한다. 조합 중 ⌘숫자는 이동 없이 이벤트 목록에서 제거한다. | 공용 창에 AppKit 뷰를 붙인다. 조합 중 창 단축키는 소비하거나 예약하지 않는다. 활성 창의 ⌘1·⌘2·⌘3과 별도로, 백그라운드 이동은 명시적으로 등록한 전역 명령에만 허용한다. |

이하 내용은 **Rust 코어와 AppKit 셸의 설계안**이다. 이 저장소에는 아직 Rust 앱이 없다. Rust 코드 블록을 순서대로 합치면 표준 라이브러리만 쓰는 타입과 메서드 선언이 된다.

## 누가 무엇을 연결하는가

| 소유자 | 등록할 때 | 실행할 때 |
| --- | --- | --- |
| `shell-app` | 리비전을 고정한 두 외부 라이브러리의 `ModuleFactory`와 표면별 `ModuleViewFactory`를 짝짓는다. | AppKit 메인 루프, OS 권한·단축키, 창·사이드바·설정 프레임·패널, 공통 디자인과 모듈별 뷰 어댑터를 맡는다. |
| `shell-core` | 내장 카탈로그를 검증해 명령 키 `(ModuleId, ActionId)`와 표시 키 `(ModuleId, SurfaceId)`를 색인한다. | 설치와 활성화, 메뉴 구성, 설정 저장 범위, 현재 경로와 장착한 표면을 관리하고 입력과 효과를 검증한다. |
| 두 기능 라이브러리 | 각자 선택형 사이드바 항목, 설정 스키마, 명령, 입력 기본값, 표면, 기능 요건을 선언한다. | 설정의 의미와 적용 규칙, 내부 경로, 씬 초안과 녹음·입력 세션 등 기능 데이터와 작업을 맡는다. 다른 모듈을 직접 호출하지 않는다. |

빌드에 포함한 모듈은 셸과 한 프로세스에서 실행한다. `module-api`와 `shell-core`는 AppKit 타입을 사용하지 않는다. 표면과 뷰 팩터리가 없는 모듈도 메뉴 명령이나 전역 명령을 제공할 수 있다.

## 호출 인터페이스

```rust
use std::{any::{Any, TypeId}, rc::Rc, sync::Arc, time::Instant};

pub type ModuleError = String;
pub type Effects = Result<Vec<HostEffect>, ModuleError>;
pub type ViewState = dyn Any;

pub trait ModuleFactory {
    fn descriptor(&self) -> ModuleDescriptor;
    fn create(&self) -> Result<Box<dyn Module>, ModuleError>;
}

pub trait Module {
    fn start(&mut self, cx: ModuleContext) -> Effects;
    fn handle_action(&mut self, event: ActionEvent) -> Effects;
    fn handle_result(&mut self, result: WorkResult) -> Effects;
    fn view_state(&self, surface: SurfaceId) -> Result<&ViewState, ModuleError>;
    fn stop(&mut self) -> Result<(), ModuleError>;
}

pub struct ModuleContext {
    pub settings: Rc<dyn Settings>,
    pub results: Arc<dyn ResultSink>,
}

pub trait Settings {
    fn read(&self, key: &str) -> Result<Option<String>, ModuleError>;
    fn write(&self, key: &str, value: &str) -> Result<(), ModuleError>;
}

pub trait ResultSink: Send + Sync {
    fn post(&self, request: RequestId, outcome: WorkOutcome) -> Result<(), ModuleError>;
}
```

셸은 `Box<dyn ModuleFactory>`와 `Box<dyn Module>`로 서로 다른 구현을 보관한다. 두 트레이트는 객체 안전성(object safety)을 위해 제네릭 메서드나 구체적인 `Self` 반환을 쓰지 않는다. 아래의 메인은 AppKit 메인 스레드다. 셸은 모듈의 가변 대여를 끝낸 뒤 반환된 효과를 순서대로 처리한다. 콜백에서 들어온 새 이벤트는 큐 뒤로 보낸다.

| 메서드 | 호출 시점과 스레드 | 실패 시 처리 |
| --- | --- | --- |
| `descriptor` | 앱 시작 시 메인에서 팩터리당 한 번. 자원 획득 없이 고정 선언만 반환한다. | 선언 오류는 등록 단계에서 격리한다. |
| `create` | 켤 때마다 메인에서 새 인스턴스를 만든다. | 생성 중 자원은 팩터리가 정리한다. 반환된 인스턴스가 없으므로 `stop` 호출 없이 실패로 기록한다. |
| `start` | 인스턴스당 한 번 메인에서 설정과 결과 통로를 받고 초기화한다. | 부분 초기화에도 `stop`을 호출한다. 성공 전까지 모듈의 사이드바·툴바 항목, 표면·명령과 초기 효과를 공개하지 않는다. 설치된 모듈의 설정 탭은 유지한다. |
| `handle_action` | 메인에서 유효한 입력 한 건을 처리한다. | `Err`이면 입력을 거절하고 오류를 표시한다. 누름을 거절하면 제스처를 남기지 않는다. |
| `handle_result` | 메인에서 활성화 검사를 통과한 완료·실패·취소를 받는다. | 오래된 요청은 빈 효과로 끝낸다. 처리 오류는 해당 요청을 정리하고 표시한다. |
| `view_state` | 메인에서 최초 장착, 다시 열기, 갱신 때 불변 참조를 빌린다. | 표면 누락이나 타입 불일치는 해당 표면에 오류를 표시한다. |
| `stop` | 메인에서 전달을 끊은 뒤 호출한다. 부분 시작과 반복 정리에 안전해야 한다. | 자원 회수가 끝나지 않으면 재시작을 막고 정리 오류를 표시한다. |
| `Settings::read` / `write` | 메인에서 자기 범위의 상대 키 하나로 설정을 조회·저장한다. | 값 부재는 `Ok(None)`이다. 경로 구분자·상위 경로, 범위 이탈이나 저장 실패는 오류로 돌려주고 기존 값을 유지한다. |
| `ResultSink::post` | 작업 스레드에서도 호출 가능하다. 결과를 큐에 넣고 메인 루프를 깨운다. | 통로가 닫히면 결과를 버리고 자원을 놓는다. 모듈로 직접 전달하지 않는다. |

## 등록 정보와 검증

```rust
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct ModuleId(pub &'static str);
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct ActionId(pub &'static str);
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct SurfaceId(pub &'static str);

pub struct ModuleDescriptor {
    pub id: ModuleId,
    pub title: &'static str,
    pub menu_entry: Option<ModuleMenuSpec>,
    pub settings: Vec<SettingSpec>,
    pub actions: Vec<ActionSpec>,
    pub bindings: Vec<Binding>,
    pub surfaces: Vec<SurfaceSpec>,
}

pub struct ModuleMenuSpec {
    pub surface: SurfaceId,
}

pub struct SettingSpec {
    pub key: &'static str,
    pub title: &'static str,
    pub kind: SettingKind,
}
pub enum SettingKind { Toggle { default: bool } }

pub struct ActionSpec {
    pub id: ActionId,
    pub title: &'static str,
    pub trigger: Trigger,
    pub input: PayloadKind,
    pub needs: Vec<Need>,
    pub views: Vec<SurfaceId>,
}
pub enum Trigger { Invoke, PressRelease }
pub enum PayloadKind { Empty, Text, Choice(&'static [&'static str]) }
pub enum Payload { Empty, Text(String), Choice(&'static str) }
pub enum Need { Required(Capability), ForBranch(Capability) }
pub enum Capability { Microphone, Model(&'static str) }

pub struct Command { pub action: ActionId, pub payload: Payload }
pub struct Shortcut { pub key: &'static str, pub modifiers: Vec<Modifier> }
pub enum Modifier { Control, Option, Command, Shift }
pub enum Binding {
    Menu(Command),
    Toolbar(Command),
    Window(SurfaceId, Shortcut, Command),
    Global(Shortcut, Command),
}

pub struct SurfaceSpec {
    pub id: SurfaceId,
    pub title: &'static str,
    pub kind: SurfaceKind,
    pub state_type: TypeId,
}
pub enum SurfaceKind { Content, Panel }
```

1. **식별자** — `ModuleId`는 안정적인 슬러그다. 첫 두 값은 `mac-dictation-toggle`, `mac-input-scenes`다. 빌드 목록 순서대로 첫 유효 등록을 유지한다. 빈 ID·표시명, 중복 모듈 ID, 모듈 안의 중복 명령 ID나 표면 ID는 해당 후보의 등록을 거절하고 원인을 남긴다.
2. **참조** — 앱 메뉴·툴바·단축키는 자기 모듈의 명령과 고정 인자를 가리킨다. 창 단축키와 `views`는 선언한 표면만 가리킨다. 표면마다 종류와 상태 타입이 맞는 뷰 팩터리가 정확히 하나 있어야 한다. 잘못된 참조는 등록 시 거절한다.
3. **인자** — `Empty`는 값 없음, `Text`는 편집기가 확정한 문자열, `Choice`는 선언한 후보 중 한 값이다. 등록 때 고정 인자를, 전달 때 모든 인자를 검사한다. 명령별 빈 문자열 허용 여부 등은 모듈이 판단한다. 앱 메뉴·툴바·창·뷰는 `Invoke`만, 전역 입력은 `Invoke` 또는 인자 없는 `PressRelease`를 쓴다.
4. **조합** — 키 하나와 중복 없는 보조키 집합을 정규화한다. 기본 단축키에는 Control·Option·Command 중 하나 이상이 필요하다. 단독 문자, 알 수 없는 키, 중복 기본 연결은 선언 오류다. 다른 모듈이나 OS와의 실행 시 충돌은 아래처럼 개별 연결만 처리한다.
5. **사이드바** — `menu_entry`는 모듈당 최대 하나다. `Some`이면 `surface`가 자기 모듈의 `SurfaceKind::Content`를 가리켜야 한다. 누락된 표면이나 `Panel`을 가리키면 등록을 거절한다. `None`도 유효하다.
6. **설정 행** — `settings`의 각 행에 표시명과 모듈 안에서 유일한 상대 키가 필요하다. 빈 키, 경로 구분자, `.`과 `..`은 거절한다. 첫 두 모듈의 행은 모두 기본값을 갖는 스위치(`Toggle`)다.

## 사이드바와 설정

셸은 등록 시 얻은 선언과 로컬에 저장한 상태를 합쳐 공용 창을 구성한다. 공용 창의 표시 여부, 현재 라우트와 선택한 설정 탭은 세션에만 둔다.

| 셸이 구성하는 곳 | 포함 조건과 선택 동작 |
| --- | --- |
| 홈 | 본문에는 설치한 모듈 목록만 둔다. 보이는 사이드바 항목이 있으면 **열기**로 해당 본문을 열고, 그 외에는 **모듈 설정**으로 해당 탭을 연다. |
| 마켓플레이스 | 유효하게 등록한 모든 모듈을 표시한다. 미설치면 설치, 설치 후에는 활성화·비활성화와 삭제를 제공한다. 카탈로그와 코드는 앱에 포함되어 다운로드가 없다. |
| 설정 | **기본 설정**과 설치된 모듈당 탭 하나를 둔다. 비활성 모듈과 사이드바 항목이 없는 모듈도 포함한다. |
| 모듈 사이드바 항목 | 활성 상태이고 `menu_entry`가 `Some`일 때만 표시한다. `ModuleDescriptor.title`을 이름으로 쓰고, 선택 시 활성 여부를 다시 확인해 `(ModuleId, surface)`의 본문을 장착한다. |

**메뉴 순서** — 홈·마켓플레이스·설정은 항상 존재한다. 셸은 이 세 고정 항목의 키와 모듈 항목의 키(`ModuleId`)를 구분해 한 목록에 저장한다. 복원할 때 알 수 없는 키와 중복을 제거하고 누락된 키를 뒤에 붙인다. 기본 설정에서 보이는 두 항목을 옮기면 전체 목록에서 두 위치만 맞바꾼다. 숨은 항목은 자리를 유지해 재활성화하면 원래 위치에 나타난다.

**명령과 탐색** — `menu_entry`는 사이드바에서 모듈 본문으로 이동할 때 사용하는 선언이다. `Binding::Menu(Command)`는 앱 메뉴에 명령을 제공하며 선택하면 `Source::Menu`로 전달된다. 툴바 버튼은 `Binding::Toolbar(Command)`와 `Source::Toolbar`로 연결하는 안을 제안한다. 두 명령 연결 모두 사이드바 항목을 만들지 않는다.

**모듈 설정** — `settings`는 모듈이 등록할 때 제공하는 필수 필드다. 셸은 선언 순서대로 행을 그리고, 행이 없어도 설치된 모듈의 탭을 유지한다. `Settings`는 같은 값을 읽고 쓰는 저장 통로다. 셸은 등록 ID로 `modules/<ModuleId>/` 범위를 정한다. 탭에서 편집할 때는 설치 여부와 선언된 키·형식을 확인해 이 범위에 직접 저장한다. `create`·`start`·`view_state`나 권한 요청이 필요 없다.

스위치 값은 `true` 또는 `false` 문자열로 저장하고 값이 없으면 선언한 기본값을 쓴다. 저장이 실패하면 기존 값을 유지한다. 활성 모듈은 `ModuleContext.settings`로 같은 값을 읽는다. 비활성 중에 바꾼 값도 다음 `start`에서 읽을 수 있다. 설정값은 설치 목록과 별도로 보존하며 기능 데이터는 이 범위에 저장하지 않는다.

**기본 설정** — 셸이 메뉴 순서와 테마(시스템·밝게·어둡게), 밝고 어두운 팔레트의 바탕·보조·강조 색을 로컬에 저장한다. 시스템 모드에서는 macOS의 밝기를 따른다. 프리셋(기본·세이지·오션·라벤더·샌드)과 개별 색 편집은 현재 밝기에만 적용·저장하며 **기본**은 해당 밝기의 재정의만 지운다. [공통 디자인](design-system.md)의 60/30/10은 도색 원칙과 작은 무라벨 견본의 너비에 쓰며 앱에는 비율 수치나 큰 미리보기를 표시하지 않는다. 장기 설계에서는 셸이 단축키 재정의도 저장한다.

## 수명 주기

저장할 때는 모듈별로 **미설치**, **설치 후 비활성**, **설치 후 활성**을 구분한다. Rust 셸이 실행 중에 관리하는 시작·정리·실패 상태와 `ActivationId`는 세션에만 유효하다.

```mermaid
stateDiagram-v2
    accTitle: 내장 모듈의 등록과 설치, 활성화와 삭제
    accDescr: 등록한 모듈을 설치하면 비활성 상태가 된다. 끄거나 삭제하면 UI와 권한 대기, 작업을 정리한다. 끄면 설치를 유지하고 삭제하면 카탈로그와 설정값을 남겨 재설치할 수 있다. 정리가 끝나야 재시작할 수 있다.
    state "등록 검사" as Check
    state "등록 거절" as Rejected
    state "카탈로그 · 미설치" as Available
    state "설치됨 · 비활성" as Inactive
    state "시작 중" as Starting
    state "활성" as Active
    state "UI · 권한 대기 · 작업 정리" as Stopping
    [*] --> Check
    Check --> Rejected : 선언 오류
    Check --> Available : 등록
    Check --> Inactive : 설치 기록 복원
    Available --> Inactive : 설치 · 재설치
    Inactive --> Available : 삭제 · 설정값 유지
    Inactive --> Starting : 활성화 · 재시도
    Starting --> Active : start 성공
    Starting --> Inactive : create 실패
    Starting --> Stopping : start 실패
    Active --> Stopping : 끄기 · 삭제 · 앱 종료
    Stopping --> Stopping : 실패 시 정리 재시도
    Stopping --> Inactive : 끄기 · 시작 실패
    Stopping --> Available : 삭제 · 설정값 유지
    Stopping --> [*] : 앱 종료
```

- **등록과 복원** — 앱 시작 시 셸은 유효한 선언을 카탈로그에 넣고 ID별로 설치 기록을 읽는다. 설치된 모듈 중 활성으로 저장한 것만 다시 시작한다. 활성 기록만으로 실행 중인 인스턴스나 권한을 복원하지 않는다.
- **설치와 재설치** — 마켓플레이스에서 설치하면 홈 목록과 설정 탭에 추가하고 같은 등록 ID의 설정값을 읽는다. 이 단계에서는 인스턴스를 만들거나 입력을 연결하지 않는다. 미설치 모듈은 바로 켤 수 없다.
- **켜기** — 셸이 매번 새 `ActivationId`를 발급하고 `create → start`를 호출한다. 성공하면 활성으로 전환하고 선언에 따라 사이드바·툴바·명령·입력·표면을 연결한 뒤 초기 효과를 처리한다. 시작 중 들어온 결과도 그 뒤에 검사한다. 시작 중이거나 이미 켜진 모듈을 다시 켜도 인스턴스를 늘리지 않는다.
- **창 닫기** — 장착과 활성화는 별개다. 공용 창을 숨기거나 다른 모듈을 선택해도 활성 모듈은 전역 입력과 결과를 받는다. 다시 열면 최신 상태를 읽는다.
- **공통 정리** — 먼저 활성화 ID를 무효화하고 입력과 결과를 차단한다. 셸이 해당 모듈의 눌림 기록·단축키·명령·사이드바·툴바 연결과 뷰 송신기를 해제하고 본문·패널·모달을 닫는다. 선택 중인 모듈 본문이 사라지면 홈으로 돌아간다. 권한 대기는 해제하고 늦은 응답은 버린다. macOS에 저장된 권한 결정은 유지한다. 모듈은 `stop`에서 타이머와 작업을 취소하고 마이크와 서비스 자원을 놓는다. 작업 종료를 기다리며 메인 루프를 막지 않는다.
- **끄기·삭제·종료** — 끄면 비활성으로 저장하고 홈 목록과 설정 탭을 유지한다. 삭제하면 설치 목록과 탭에서 제거하고 선택 중이던 해당 탭은 기본 설정으로 돌린다. 비활성 모듈은 바로 삭제할 수 있다. 삭제 후에도 카탈로그와 설정값은 남는다. 앱 종료 시에는 실행 자원만 정리하고 저장된 활성 선택을 유지한다.
- **실패와 재시작** — `create` 실패는 즉시, `start` 실패는 공통 정리 후 비활성 상태에서 원인과 재시도를 제공한다. `stop`이 실패하면 인스턴스와 정리 목적을 보관하고 정리만 재시도한다. 정리 완료 전에는 삭제를 완료하거나 새 인스턴스를 만들지 않는다. 재시작에는 새 ID를 쓴다. 한 모듈의 실패가 다른 모듈의 활성화나 종료를 막지 않는다.

## 명령 전달

```rust
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct ActivationId(pub u64);
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub struct RequestId(pub u64);

pub struct ActionEvent {
    pub command: Command,
    pub source: Source,
    pub phase: Phase,
    pub at: Instant,
}
pub enum Source { Menu, Toolbar, Window(SurfaceId), Global, View(SurfaceId) }
pub enum Phase { Invoke, Press, Release }

pub struct WorkResult {
    pub module: ModuleId,
    pub activation: ActivationId,
    pub request: RequestId,
    pub outcome: WorkOutcome,
}
pub type WorkOutcome = Result<WorkValue, ModuleError>;
pub enum WorkValue { Data(Box<dyn Any + Send>), Permission(bool), Confirmed(bool) }
```

### 입력을 고르는 순서

1. `shell-app`은 입력 시점의 단조 시각을 기록한다. 일반 문자·조합·확정은 편집기가 먼저 받는다. 창 단축키는 대상 표면이 장착된 키 윈도우에서 정확히 일치한 첫 누름에만 적용한다. 조합 중에는 단축키를 소비하거나 예약하지 않는다. 확정 문자를 원래 필드에 반영한 뒤 새로 누른 키만 받는다.
2. 앱 메뉴·툴바·창·전역 입력은 활성화할 때 묶은 ID와 명령을 사용한다. 뷰는 셸이 장착 시 발급한 송신기로 `Command`만 보낸다. 셸이 모듈·활성화·표면·장착 시점을 확인하고 `Source`를 붙인다. 교체된 뷰의 이벤트와 `ActionSpec.views`에 없는 발신 표면은 거절한다.
3. `shell-core`는 활성화, 명령 키, 출처, 단계, 인자, 기능 요건을 검사한 뒤 메인에서 `handle_action`을 호출한다. 메뉴와 창 키가 같은 입력에 중복 반응하지 않게 한 경로만 선택한다. 단발 명령은 `Invoke` 한 번으로 끝난다.

### 전역 단축키와 받아쓰기

셸이 전역 조합을 한곳에서 등록한다. 같은 범위의 기존 연결과 충돌하거나 OS가 거절하면 기존 연결을 유지하고 새 연결에만 이유를 표시한다. 메뉴·창 입력과 다른 기능은 계속 동작한다. 변경할 때는 후보 등록과 설정 저장이 모두 성공한 뒤 기존 연결을 교체한다. 실패하면 후보 등록만 되돌린다.

| 상황 | 셸의 전달 규칙 | 받아쓰기 모듈의 처리 |
| --- | --- | --- |
| 최초 `Press` | 등록 핸들과 누름을 수락한 `(ModuleId, ActivationId, ActionId)`를 묶는다. `handle_action`의 `Ok`가 수락이다. 반복 누름은 무시한다. | 시각과 누름을 기록하고 길게 누르기 판정을 예약한다. |
| 길게 누르는 동안 | 권한 요청을 중개한다. 권한이나 모델 준비 여부로 전체 제스처를 차단하지 않는다. | 아직 누른 상태인지 확인하고 녹음 분기에만 요건을 적용한다. 마이크가 거부되면 사유와 텍스트 입력 경로를 제공한다. |
| `Release` | 기록을 한 번 꺼내 원래 활성화로만 보낸다. 현재 포커스·권한·명령 사용 가능 여부를 다시 적용하지 않는다. 짝 없는 뗌은 버린다. | 처리 오류가 나도 타이머와 권한 대기를 무효화하고 진행 중인 녹음을 한 번 끝낸다. 짧게 두 번 눌렀다면 두 번째 뗌에서 텍스트 모드로 전환한다. |
| 누른 채 변경·해제 | 단축키 교체는 뗌 뒤로 미룬다. 모듈을 끄면 기록을 지우고 이전 등록에서 늦게 온 뗌을 새 인스턴스에 전달하지 않는다. | 뗌을 받지 못해도 `stop`에서 제스처·녹음·권한 대기를 정리한다. |

`Required`는 새 명령 전체에 필요한 조건이고 `ForBranch`는 특정 분기에서만 확인한다. OS 권한 상태는 셸이, 모델 준비 상태는 모듈이 확인한다. 마이크와 전사 모델은 받아쓰기 제스처의 `ForBranch`다. 둘 중 하나라도 준비되지 않으면 오류 원인과 복구 방법, 텍스트 입력을 여는 동작을 제공한다. 오류 자체로 포커스를 요청하지 않는다. 텍스트 열기·취소와 씬 이동에는 마이크가 필요 없다.

## 화면 갱신

```rust
pub enum DisplayPolicy { KeepFocus, RequestFocus }
pub enum HostEffect {
    Invalidate(SurfaceId),
    Show(SurfaceId, DisplayPolicy),
    Hide(SurfaceId),
    Confirm(RequestId, String),
    RequestPermission(RequestId, Capability),
    Availability(Capability, bool, String),
}
```

`HostEffect`는 실행을 요청하는 값이다. 셸이 발신 활성화와 그 모듈의 선언을 다시 확인한다. 다른 모듈의 표면이나 권한에 대한 요청은 거절하고 해당 오류만 표시한다.

| 요청 | 셸의 처리 |
| --- | --- |
| `Invalidate(surface)` | 같은 처리 차례에 같은 표면에 온 갱신을 모은다. 보이는 표면만 다시 그리고 숨은 표면은 다음 장착·표시 때 최신 상태를 읽는다. 선택·표시·포커스를 바꾸지 않는다. |
| `Show(surface, KeepFocus)` | 앱을 활성화하거나 포커스를 옮기지 않는다. `Content`는 현재 보이는 자기 본문만 갱신한다. 창이 숨었거나 다른 모듈이 선택됐으면 모듈만 내부 경로를 기억한다. 셸은 현재 선택과 다음에 열 모듈을 바꾸지 않는다. `Panel`은 비활성으로 표시할 수 있다. |
| `Show(surface, RequestFocus)` | 셸이 직접적인 사용자 요청과 현재 대상을 확인한다. 허용하면 공용 창 본문을 장착하거나 패널을 열어 입력 포커스를 준다. 근거가 없으면 포커스를 옮기지 않는다. |
| `Hide(surface)` | 자기 보조 패널을 닫는다. 공용 창의 열기·닫기는 셸이 결정한다. |
| `Confirm` / `RequestPermission` | 사용자 동작에 근거한 확인 모달이나 선언한 OS 권한 요청을 셸이 비동기로 중개한다. 같은 요청 ID에 `Confirmed` 또는 `Permission`을 돌려준다. 취소·거부는 `false`, 표시 실패는 `Err`다. |
| `Availability` | 모듈이 모델 준비 여부와 이유를 알린다. 셸은 관련 명령·설정의 상태만 바꾼다. |

**그리기 순서** — `shell-app`이 표시 키로 `ModuleViewFactory`를 찾는다. 메인에서 `Module::view_state(surface)`가 반환한 읽기 전용 상태를 `SurfaceSpec.state_type`과 대조하고 어댑터가 `downcast_ref`로 구체 타입을 확인한다. 예를 들어 씬 어댑터는 `ScenesViewState`의 현재 화면과 초안을 읽는다. `DesignContext`로 스타일을 적용하고 필요한 값만 뷰에 복사한다. 대여한 참조는 그리기가 끝나면 놓는다. 뷰는 모듈을 변경하지 않고 다음 입력을 같은 명령 큐로 보낸다.

## 비동기 결과와 화면 전환

셸은 `ResultSink`를 발급할 때 `(ModuleId, ActivationId)`를 고정한다. 모듈은 같은 활성화 내에서 재사용하지 않는 `RequestId`를 붙여 작업을 시작한다. 작업은 소유한 데이터와 결과 통로만 받아 메인 밖에서 녹음 처리나 모델 추론을 수행한다. `post`를 호출하면 셸이 고정한 두 ID를 붙여 `WorkResult`를 만든다.

```mermaid
sequenceDiagram
    accTitle: 자연어 이동 요청과 늦은 결과 판별
    accDescr: 셸은 활성화가 바뀐 결과를 버리고 씬 모듈은 대체된 요청을 버린다. 유효한 목적지만 현재 화면에 반영하고 셸이 상태를 다시 읽는다.
    participant A as 셸 앱
    participant C as 셸 코어
    participant M as 씬 모듈
    participant W as 추론 작업
    A->>C: 확정한 명령 문장
    C->>M: handle_action
    M->>W: 문장과 요청 ID
    M-->>C: 진행 상태 갱신 요청
    W-->>A: ResultSink로 결과 전달
    A->>C: 메인 큐에서 결과 처리
    alt 이전 활성화
        C->>C: 모듈 호출 없이 폐기
    else 현재 활성화
        C->>M: handle_result
        alt 취소 또는 대체된 요청
            M-->>C: 빈 효과
        else 한글 조합 중
            M-->>C: 목적지를 보류하고 빈 효과 반환
        else 즉시 이동 가능
            M-->>C: 경로 변경 후 Invalidate
            C->>M: 보이는 본문만 view_state
            M-->>C: 읽기 전용 상태
            C-->>A: 뷰에 반영
        end
    end
```

- **셸 검사** — 입력·작업·권한·모달 결과를 같은 메인 큐에서 직렬 처리한다. 활성 상태와 활성화 ID가 모두 일치해야 모듈을 호출한다. 해제 후 같은 모듈을 다시 켰어도 이전 결과는 버린다.
- **모듈 검사** — 목적이 같은 새 요청이나 수동 이동이 이전 요청을 대체한다. 취소·대체·중복 결과는 상태 변경 없이 버린다. 대기 중인 요청에 맞는 결과 종류인지 검사하고 `Data`는 기대한 구체 타입으로 변환한다. 유효한 결과는 한 번만 소비한다. 타입 오류·처리 실패·모호한 문장은 현재 화면과 초안을 유지하고 이유를 표시한다.
- **조합 중 도착** — 씬 뷰는 조합 시작·종료를 범위가 지정된 뷰 명령으로 알린다. 모듈은 판정된 목적지와 요청 ID만 보류하고 즉시 반환한다. 확정 문자열을 반영한 뒤 종료 명령에서 여전히 최신인지 확인한다. 유효할 때만 이동한다. 창 단축키 자체는 보류 대상이 아니다.

## 첫 두 모듈의 등록 예시

다음은 씬과 받아쓰기를 연결할 때 사용할 Rust 선언 예다. 설정 탭은 설치 시점에 생기며, 아래 키는 각 등록 ID 안에서만 쓴다.

| 모듈과 등록 ID | `menu_entry` | 활성화 후 진입점 |
| --- | --- | --- |
| 씬 · `mac-input-scenes` | `Some(ModuleMenuSpec { surface: SurfaceId("main") })` | 사이드바 **씬**에서 공용 창의 `main` 본문을 연다. |
| 받아쓰기 · `mac-dictation-toggle` | `None` | 사이드바 항목 없이 툴바에서 녹음 시작·종료와 텍스트 입력을 선택한다. |

| 설정 탭 | `SettingSpec.key` | 표시명 | `Toggle` 기본값 |
| --- | --- | --- | --- |
| 씬 | `largeText` | 초안과 상세 화면의 글자 크게 표시 | `false` |
| 씬 | `showCharacterCount` | 글자 수 표시 | `true` |
| 받아쓰기 | `showRecordingTimer` | 녹음 경과 시간 표시 | `true` |

**장기 명령과 표면** — 아래 명령·표면 이름은 초기 구현 후보다. 씬의 내부 경로인 홈·상세·설정은 셸의 고정 메뉴나 모듈 설정 탭과 별개다.

| 모듈과 명령 | 입력과 인자 | 기능 상태와 효과 |
| --- | --- | --- |
| 받아쓰기 `gesture` | 전역 ⌃⇧Space · `PressRelease` · `Empty` | 녹음할 때 `Show(recording, KeepFocus)`로 패널을 표시한다. 뗀 뒤 전사 결과가 유효하면 `Invalidate(recording)`을 보낸다. |
| 받아쓰기 `toggle-recording` | 툴바 · `Invoke` · `Empty` | 녹음 시작 시에만 권한과 모델을 확인한다. 녹음 상태 패널은 `KeepFocus`로 표시하고 다시 누르면 녹음을 끝낸다. |
| 받아쓰기 `open-text` | 툴바·앱 메뉴 또는 오류 안내의 버튼 · `Invoke` · `Empty` | 짧게 두 번 눌렀을 때와 같은 텍스트 상태로 전환한다. `Show(text-input, RequestFocus)`를 요청한다. |
| 받아쓰기 `submit` / `cancel` | `text-input` 뷰 · `Text` / `Empty` | 확정한 문장을 처리하거나 취소하고 `Hide(text-input)`을 보낸다. 파일 교체가 필요하면 `Confirm`의 승인을 먼저 받는다. |
| 씬 `navigate` | `main`의 창 단축키 ⌘1·⌘2·⌘3 또는 뷰 · `Choice(home / detail / settings)` | `main`은 단일 `Content`다. 초안을 유지하고 `Invalidate(main)`으로 본문과 선택 표시를 갱신한다. |
| 씬 `set-draft` / `resolve` | `main` 뷰 · `Text` | 초안 수정과 자연어 이동을 구별한다. 후자만 로컬 모델을 요구한다. 모델이 없어도 직접 이동할 수 있다. |

**받아쓰기 패널** — 두 표면 모두 `SurfaceKind::Panel`이다. `shell-app`이 `recording`은 키 윈도우가 될 수 없게, `text-input`은 사용자가 요청하면 포커스를 받을 수 있게 조립한다. 마이크·모델 오류는 원인과 텍스트 입력 경로만 표시한다. 사용자가 입력을 선택하면 녹음 패널을 숨기고 텍스트 패널을 연다.

**백그라운드 이동** — 별도로 설정한 전역 조합을 `navigate`에 연결한다. 씬 모듈은 내부 경로를 바꾸고 `Invalidate(main)`을 보낸다. 공용 창이 숨었거나 사용자가 다른 모듈을 보고 있다면 셸은 현재 선택과 다음에 열 모듈을 그대로 둔다. 사용자가 다시 씬을 열 때 최신 경로를 그린다. 이 과정에서 녹음 세션과 전면 앱의 포커스를 유지한다.

## 구현 통과 기준

다음은 구현 후 가짜 모듈·가짜 OS 어댑터와 실제 Mac에서 확인할 조건이다.

| 시나리오 | 통과 조건 |
| --- | --- |
| 중복 ID·설정 키, 범위를 벗어난 키, 없는 명령, 패널을 가리키는 사이드바 항목, 잘못된 단축키·인자, 뷰 팩터리 누락 | 오류가 있는 후보만 거절한다. 먼저 등록한 유효 모듈과 저장된 설정값은 유지된다. |
| 등록 → 설치 → 비활성 상태에서 설정 변경 | 미설치 모듈은 마켓플레이스에만 보인다. 설치하면 홈과 설정에 추가된다. 편집까지 다운로드·인스턴스 생성·권한 요청·명령 연결은 모두 0회다. |
| 씬과 받아쓰기 활성화 → 메뉴 재정렬 → 씬 끄기와 다시 켜기 | 고정 메뉴 세 개를 모두 이동할 수 있다. 씬 항목은 꺼지면 숨고 켜면 저장한 위치에 한 번만 나타난다. 받아쓰기는 툴바에서 동작하고 앱 메뉴 명령이 있어도 사이드바에 추가되지 않는다. |
| 선택한 씬 끄기 → 비활성 설정 편집 → 삭제 → 재설치 | 본문은 홈으로 돌아가고 설정 탭은 삭제할 때까지 남는다. 해당 모듈을 삭제하면 선택한 탭이 기본 설정으로 돌아간다. 카탈로그에서 다시 설치하면 비활성 상태로 기존 값이 복원된다. |
| 권한 대기나 작업 중 활성 모듈 삭제 → 정리 실패 → 재시도 | 입력·표면·패널과 툴바 연결을 끊고 늦은 응답을 버린다. 정리가 끝나기 전에는 재설치할 수 없다. 완료 후에는 해당 인스턴스와 작업이 남지 않는다. |
| 밝은 팔레트 편집 → 어두운 팔레트에서 기본 선택 → 앱 재실행 | 밝은 팔레트의 변경, 메뉴 순서, 설치·활성 선택과 모듈별 설정값이 유지된다. 어두운 팔레트만 초기화된다. 이전 활성화 ID·창 경로·선택 탭은 복원하지 않는다. |
| 시작 도중 실패 → 정리 실패 → 정리 완료 → 재시작 실패 → 재시도 | 정리 중 새 인스턴스와 공개 연결은 0개다. 성공한 뒤 메뉴·단축키는 각각 한 번만 동작한다. |
| 조합 충돌, 변경 저장 실패, 마이크 거부, 모델 미준비 | 기존 조합은 그대로 동작한다. 오류가 포커스를 가져오지 않는다. 사용자가 메뉴나 두 번 누르기로 텍스트 입력을 열고 취소할 수 있다. 직접 씬 이동도 가능하다. |
| 누름 반복, 권한 대기 중 뗌, 누른 채 해제 후 재활성화 | 정상 상태에서 길게 눌렀다 떼면 녹음 시작·종료가 각각 한 번이다. 늦은 권한 응답으로 녹음을 시작하지 않는다. 이전 뗌이 새 인스턴스로 가지 않는다. |
| 한글 조합 중 ⌘2와 추론 결과 도착, 이어서 수동 이동 | 키는 소비·재생하지 않는다. 확정 문자는 원래 초안에 남고 대체된 추론 결과가 수동 이동을 덮어쓰지 않는다. |
| 숨은 창이나 다른 모듈에서 전역 이동, 녹음 패널 표시, 재장착 | 창 표시·모듈 선택·포커스가 바뀌지 않는다. 씬을 다시 선택하면 최신 경로가 보인다. 교체 전 뷰의 송신기는 동작하지 않는다. |
| 작업 중 끄고 다시 켜기, 현재 요청 결과를 두 번 전달 | 이전 활성화의 결과로 인한 상태·UI 변경은 0회다. 현재 요청의 완료는 한 번만 적용한다. |
