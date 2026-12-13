# mac-module-shell 아키텍처

**마켓플레이스에는 등록한 모듈이, 홈에는 설치한 모듈이 보인다.** 설치한 모듈을 활성화하면 그 모듈의 기능을 쓸 수 있다. 예를 들어 씬은 사이드바에서 열어 초안을 편집하고, 받아쓰기는 그 화면을 유지한 채 툴바에서 시작한다.

현재 **SwiftUI·AppKit 프로토타입**의 데이터와 화면은 [셸이 관리하는 공용 데이터](#셸이-관리하는-공용-데이터)와 그림 4에서 다룬다. 그림 1~3은 **Rust·AppKit 장기 설계**다. 이 저장소에 Rust 구현은 아직 없다. 입력과 수명 주기는 [모듈 등록 계약](module-contract.md), 화면 구성과 조작은 [공통 디자인](design-system.md)을 참고한다.

## 실행 구조

장기 설계에서는 하나의 `.app` 안에서 `ShellApp`이 AppKit 메인 루프를 실행한다. 두 모듈을 함께 켤 수 있으며, 공용 창을 닫아도 활성 모듈은 등록한 백그라운드 명령을 받는다.

```mermaid
flowchart TB
    accTitle: 하나의 macOS 앱에서 받아쓰기와 씬 전환을 함께 실행하는 구조
    accDescr: ShellApp이 메뉴와 키 입력, 백그라운드 결과를 메인 스레드에 모은다. ModuleRuntime은 대상 모듈을 호출하고 표시 요청을 검증한다. 셸은 모듈의 상태를 읽어 공용 창이나 보조 패널을 갱신한다.
    input["메뉴 · 창 입력 · 전역 단축키"] --> app
    work["녹음 · 전사 · 목적지 추론"] -->|WorkResult| app
    app["shell-app · ShellApp<br/>메인 스레드에서 순서대로 처리"] --> runtime
    runtime["shell-core · ModuleRuntime<br/>명령 연결 · 활성화 확인"]
    runtime <--> dict["받아쓰기 모듈<br/>입력 세션 · 내보내기"]
    runtime <--> scenes["씬 모듈<br/>현재 경로 · 초안"]
    runtime -->|HostEffect 검증 결과| host["shell-app · WindowHost<br/>ViewState로 뷰 갱신"]
    host --> content["공용 창 본문<br/>홈 · 상세 · 설정"]
    host --> panel["보조 패널<br/>녹음 표시 · 텍스트 입력"]
```

**그림 1. 런타임에서 입력과 결과가 이동하는 경로.** 양방향 화살표는 셸의 호출과 모듈의 응답이다. 그림 속 본문의 홈·상세·설정은 씬을 열었을 때의 내부 경로다. 셸은 명령마다 대상 모듈 하나를 호출하며, 받아쓰기 패널을 표시해도 씬 본문을 교체하지 않는다.

1. **입력** — `ShellApp`이 메뉴·창·전역 입력을 모은다. `ActionRouter`는 `(ModuleId, ActionId)`로 대상을 정하고 `ModuleRuntime`이 활성 모듈에 `ActionEvent`를 전달한다.
2. **작업 완료** — 모듈은 오래 걸리는 작업을 별도 스레드로 보내고 `ModuleContext`의 결과 통로로 `WorkResult`를 같은 메인 스레드 큐에 넣는다. 셸은 통로에 부여한 `ActivationId`가 유효할 때만 `Module::handle_result`를 호출한다. 모듈은 자신이 매긴 `RequestId`로 요청이 여전히 유효한지 확인한다.
3. **화면 반영** — `ModuleRuntime`이 모듈의 요청(`HostEffect`)을 검증하면 `ShellApp`이 표시 정책을 적용한다. `WindowHost`는 `(ModuleId, SurfaceId)`로 뷰 팩터리를 찾고, 그릴 때 `Module::view_state`로 읽은 `ViewState`를 반영한다. 작업 스레드는 창을 직접 조작하지 않는다.

## 빌드와 등록

```mermaid
flowchart TB
    accTitle: 셸과 외부 모듈 라이브러리의 Cargo 의존 방향
    accDescr: shell-app은 shell-core와 두 외부 모듈 라이브러리, module-api를 직접 참조한다. shell-core와 각 모듈은 같은 module-api에 의존한다. 두 모듈 사이에는 직접 의존성이 없다.
    app["shell-app<br/>AppKit · 앱 조립"] --> core["shell-core<br/>등록 · 활성화 · 라우팅"]
    app --> dict["mac-dictation-toggle<br/>받아쓰기 라이브러리"]
    app --> scenes["mac-input-scenes<br/>씬 라이브러리"]
    app --> api["module-api<br/>공유 Rust trait · 값 타입"]
    core --> api
    dict --> api
    scenes --> api
```

**그림 2. Cargo 의존 관계.** 화살표의 출발점이 도착점에 의존한다. 두 외부 라이브러리는 같은 `module-api`의 trait을 구현한다. `shell-core`는 구체적인 모듈 이름이나 AppKit 타입 없이 등록과 실행을 처리한다.

| 코드 위치 | 첫 구현의 책임 |
| --- | --- |
| `crates/shell-app` | 앱 진입점, macOS 연동, 공통 AppKit UI, 각 모듈의 AppKit 뷰 어댑터와 팩터리 등록 목록 |
| `crates/shell-core` | Rust로 작성한 등록 정보 검증, 수명 주기, 명령 전달, 단축키 충돌 판정 |
| `crates/module-api` | Rust trait과 값 타입. OS 핸들과 AppKit 객체는 경계 밖에 둔다. |
| 두 외부 저장소 | 기능 상태와 서비스, `ModuleFactory`와 `Module` 구현. 독립 검증용 앱과 통합용 라이브러리가 기능 코드를 공유한다. |

**빌드할 때** 셸의 Cargo 워크스페이스에서 두 외부 라이브러리의 리비전을 고정한다. `shell-app`이 기능 팩터리와 각 표시 대상의 뷰 팩터리를 짝지어 목록에 넣는다. 모듈 추가에는 새 빌드가 필요하다.

### 등록 → 설치 → 활성화

1. **등록** — 앱에 내장한 로컬 카탈로그가 마켓플레이스의 전체 목록을 정한다. 현재는 `ShellModule.allCases`를 쓴다. 장기 설계에서는 부팅 때 `ModuleDescriptor`의 식별자·참조와 표면별 뷰 팩터리를 검증해 등록한다.
2. **설치** — 마켓플레이스에서 설치하면 다운로드 없이 `available`(미설치)에서 `installed`(설치·비활성)로 바뀐다. 홈 목록과 설정에 모듈이 추가된다.
3. **활성화와 비활성화** — 마켓플레이스에서 켜면 `active`(설치·활성)가 되어 기능을 쓸 수 있다. 끄면 `installed`로 돌아가고 홈과 설정에는 남는다. 장기 런타임은 부팅 때 설치와 활성 조건을 모두 만족하는 모듈만 시작한다. 등록이나 시작에 실패하면 해당 모듈에 원인을 표시하고 나머지는 계속 실행한다.
4. **삭제와 재설치** — 마켓플레이스에서 삭제하면 활성 기능을 해제하고 `available`로 돌린다. 홈과 설정에서 해당 항목이 사라져도 카탈로그와 모듈별 설정값은 남는다. 재설치하면 이전 설정값을 복원하고 비활성으로 시작한다.

## 클래스와 trait의 관계

```mermaid
classDiagram
    direction TB
    accTitle: 셸의 객체 소유 관계와 Rust 모듈 및 AppKit 뷰의 구현 경계
    accDescr: ShellApp은 ModuleRuntime과 WindowHost를 소유한다. 런타임은 등록부와 라우터 및 단축키를 관리하고 모듈 팩터리로 활성 인스턴스를 만든다. 두 기능은 Module을 구현하며 WindowHost는 디자인과 뷰 팩터리를 조합한다.
    class ShellApp {
        -main_queue
        +dispatch()
        +apply_effects()
    }
    class ModuleRuntime {
        -active
        +activate(ModuleId)
        +deactivate(ModuleId)
    }
    class ModuleRegistry {
        -factories
        +register()
        +lookup()
    }
    class ActionRouter {
        -routes
        +resolve()
    }
    class ShortcutRegistry {
        -bindings
        +reserve()
        +release()
    }
    class WindowHost {
        -window
        -panels
        +present()
    }
    class DesignSystem {
        -tokens
        +context()
    }
    class ModuleViewFactory {
        <<trait>>
        +create()
        +update()
    }
    class ModuleFactory {
        <<trait>>
        +descriptor()
        +create()
    }
    class Module {
        <<trait>>
        +start(ModuleContext)
        +handle_action(ActionEvent)
        +handle_result(WorkResult)
        +view_state(SurfaceId)
        +stop()
    }
    class DictationModule {
        -gesture
        -session
    }
    class ScenesModule {
        -screen
        -draft
    }
    class DictationViews {
        <<AppKit>>
    }
    class ScenesViews {
        <<AppKit>>
    }
    ShellApp *-- ModuleRuntime
    ShellApp *-- WindowHost
    ModuleRuntime *-- ModuleRegistry
    ModuleRuntime *-- "0..*" Module : 활성 인스턴스
    ModuleRuntime *-- ActionRouter
    ModuleRuntime *-- ShortcutRegistry
    ActionRouter --> ShortcutRegistry : 키 조회
    ModuleRegistry --> ModuleFactory : 등록
    Module <.. ModuleFactory : 생성
    Module <|.. DictationModule
    Module <|.. ScenesModule
    WindowHost --> DesignSystem : DesignContext
    WindowHost --> ModuleViewFactory : 뷰 생성
    ModuleViewFactory <|.. DictationViews
    ModuleViewFactory <|.. ScenesViews
```

**그림 3. 셸이 소유하는 객체와 교체 가능한 구현.** 채운 마름모 쪽이 객체를 소유하고, 점선의 빈 삼각형은 구현 대상 trait을 가리킨다. `-`는 내부 상태, `+`는 공개 메서드다. 읽기 쉽게 인자와 반환형 일부를 생략했다. 셸 내부 메서드와 구체 구현 이름은 예시다.

- **기능 연결** — `ModuleRegistry`가 팩터리와 선언을 보관한다. `ModuleRuntime`은 활성화마다 팩터리로 `DictationModule` 또는 `ScenesModule` 인스턴스를 만들고 모듈 전용 설정과 결과 통로를 담은 `ModuleContext`를 제공한다.
- **입력 연결** — `ShortcutRegistry`가 조합과 명령의 연결을 관리하고 `ActionRouter`가 해당 명령의 대상을 찾는다. OS 등록과 해제는 `ShellApp`이 수행한다.
- **뷰 연결** — `ModuleRuntime`은 선택한 모듈과 장착한 표면의 ID를 관리한다. `WindowHost`는 실제 창과 패널을 관리하며 `DesignSystem`이 제공한 `DesignContext`와 모듈의 표시 상태를 `ModuleViewFactory` 구현에 전달한다. `shell-app`의 `DictationViews`와 `ScenesViews`가 콘텐츠를 그리고 사용자 조작을 셸의 입력 경로로 돌려보낸다.

## 셸이 관리하는 공용 데이터

현재 프로토타입은 `prototype/Sources/ShellStore.swift`의 `ShellStore` 한 곳에서 화면 선택과 설정 저장을 관리한다. `prototype/Sources/ShellApp.swift`의 SwiftUI 뷰는 이 데이터를 읽어 공용 창을 구성한다. 홈의 `installedModules`와 사이드바의 `visibleMenu`는 같은 등록 정보와 저장 상태에서 계산하므로 화면마다 목록을 따로 저장할 필요가 없다.

```mermaid
flowchart LR
    accTitle: 셸의 등록 데이터와 저장 상태, 세션 상태를 사용하는 화면
    accDescr: 셸은 내장 카탈로그, 로컬에 저장한 설치·활성 상태와 설정, 이번 실행의 화면 선택을 함께 읽는다. 마켓플레이스에는 전체 모듈을, 홈과 모듈별 설정에는 설치한 모듈을 표시한다. 활성화한 씬은 사이드바에서, 받아쓰기는 툴바에서 쓴다.
    catalog["앱에 내장한 카탈로그<br/>모듈 정보 · 선택적 메뉴 선언"] --> shell
    saved["로컬 저장 · UserDefaults<br/>설치와 활성 · 메뉴 순서<br/>모드와 색 · 모듈별 설정"] --> shell
    session["실행 세션 · 메모리<br/>공용 창 · 현재 화면<br/>선택한 설정 항목"] --> shell
    shell["셸 · 공용 창 구성<br/>목록 계산 · 화면 선택<br/>현재 팔레트 적용"] --> market["마켓플레이스<br/>등록한 모든 모듈"]
    shell --> home["홈<br/>설치한 모듈만"]
    shell --> settings["설정<br/>기본 설정과 설치한 모듈"]
    shell --> sidebar["사이드바 · 지정한 순서<br/>고정 항목과 활성 모듈의 메뉴"]
    shell --> toolbar["툴바<br/>활성화한 받아쓰기"]
```

**그림 4. 공용 데이터가 화면에 반영되는 경로.** 설치 여부로 홈과 설정에 보일 모듈을 고른다. 사이드바에 모듈을 표시하려면 활성 상태와 메뉴 선언이 모두 필요하다.

### 현재 프로토타입의 저장 위치와 수명

표의 저장 키는 `ShellStore.Key`에서 가져온 `UserDefaults` 키 예시다. 상태 키가 없을 때만 프로토타입의 기본값을 쓴다. 씬은 활성, 받아쓰기는 미설치다.

| 데이터 | 관리 주체 | 저장 위치와 수명 | 사용하는 화면 |
| --- | --- | --- | --- |
| 등록 카탈로그 | 셸이 모듈 ID·이름·설명·아이콘·선택적 메뉴를 관리 | 앱에 내장한 `ShellModule`과 `menuPage`. 삭제 후에도 등록 유지 | 마켓플레이스 전체 목록, 홈과 설정의 모듈 정보, 사이드바 |
| 설치와 활성 | 셸이 모듈별로 `ModuleInstallState` 세 상태 중 하나를 기록 | `shell.state.scenes`, `shell.state.dictation`. 재실행 시 복원 | 마켓플레이스의 동작 버튼, 홈·설정 목록, 사이드바·툴바 |
| 메뉴 순서 | 셸이 숨은 모듈의 자리까지 관리 | `shell.menuOrder`. 전체 페이지 순서를 로컬에 보존 | 설정 → 기본 설정의 메뉴 순서, 사이드바 |
| 화면 모드와 팔레트 | 셸이 모드와 밝기별 색을 관리 | `shell.themeMode`, `shell.palette.light`, `shell.palette.dark`. 모드와 색 재정의를 별도로 저장 | 기본 설정의 모드·색 편집, 공용 창 전체 |
| 모듈별 설정 | 셸이 등록한 모듈별 네임스페이스에 저장하고 각 모듈의 기능에 적용 | `scenes.largeText`, `scenes.showCharacterCount`, `dictation.showRecordingTimer`. 삭제 후에도 보존 | 설치한 모듈별 설정, 씬 글자 크기·글자 수, 받아쓰기 타이머 |
| 공용 창과 탐색 | `ShellApp`의 창과 `ShellStore`의 현재 라우트(`page`)·설정 선택(`settingsModule`) | 실행 세션의 메모리. 재실행 시 홈과 기본 설정으로 시작 | 사이드바 선택, 창 본문, 설정 항목 전환 |
| 모듈 콘텐츠 | 씬 초안은 `ShellStore.sceneDraft`, 상세 여부는 `SceneEditor`, 녹음·입력 시뮬레이션은 `DictationTools`와 `DictationInput`이 관리 | 초안은 이번 실행 동안만 유지하고 녹음 표시와 입력값은 뷰의 임시 상태로 둔다. 실제 녹음·전송은 없다. | 씬 편집·상세, 받아쓰기 툴바와 한 줄 입력 시트 |

**사이드바와 설정 선택** — 홈·마켓플레이스·설정은 항상 존재한다. 기본 설정에서 세 항목을 포함해 보이는 메뉴의 순서를 바꿀 수 있다. 씬은 `menuPage`를 선언하므로 켜면 사이드바에 나타난다. 받아쓰기는 메뉴 선언 없이 켜서 툴바에서 쓴다. 보고 있던 모듈 메뉴가 사라지면 홈으로 돌아간다. 선택한 모듈을 비활성화해도 설정 탭은 유지되고, 삭제하면 기본 설정으로 돌아간다.

**모드와 색** — 기본 설정에서 시스템·밝게·어둡게 중 하나를 고른다. 시스템 모드는 macOS의 현재 밝기를 따른다. 밝은 팔레트와 어두운 팔레트에는 각각 바탕·보조·강조 세 색이 있다. 기본·세이지·오션·라벤더·샌드 프리셋을 고르거나 색을 하나씩 편집하면 현재 밝기에만 적용·저장한다. **기본**은 현재 밝기의 재정의만 지운다. 60/30/10은 색상 역할별 도색 원칙과 작은 무라벨 견본의 폭에 쓰며, 네이티브 화면에 비율 숫자나 큰 수치 미리보기를 표시하지 않는다.

### 장기 설계에서의 데이터 경계

장기 설계에서 셸은 등록 ID에 따라 `modules/<ModuleId>/` 범위의 저장소를 제공한다. 모듈은 설정의 의미·기본값·검증과 기능 상태를 소유한다. 셸이 등록 선언만으로 설정 화면을 구성하므로 비활성 모듈도 시작하지 않고 설정할 수 있다. 씬의 초안과 내부 경로, 받아쓰기의 녹음·입력 세션과 결과는 각 모듈의 콘텐츠다. 셸은 화면을 그릴 때 필요한 `ViewState`를 읽는다.

사이드바의 선택적 선언 `menu_entry`는 현재 `menuPage`에 대응한다. `Binding::Menu`는 앱 메뉴 항목과 실행할 명령을 연결하며 사이드바 항목을 만들지 않는다.

| 데이터 | 소유와 저장 위치 | 수명 | 사용하는 곳 |
| --- | --- | --- | --- |
| 활성 인스턴스와 결과 큐 | `ModuleRuntime`이 발급한 `ActivationId`와 셸의 메인 큐, 모듈이 발급한 `RequestId` | 활성화마다 새 ID를 발급한다. 해제 뒤 도착한 결과는 셸이, 대체된 요청은 모듈이 버린다. | 명령 전달, 작업·권한 결과에 따른 본문과 패널 갱신 |
| 전역 단축키 | 모듈은 기본 조합을 선언한다. 셸은 사용자 재지정을 로컬에 저장하고 `ShortcutRegistry`와 OS 등록을 관리한다. | 재지정은 재실행 뒤에도 유지한다. 등록 핸들과 누름 기록은 해제 시 정리한다. | 단축키 설정과 충돌 표시, 창 밖에서 실행하는 명령 |
| 권한과 포커스 | macOS가 권한 결정을 보관한다. 셸이 확인·요청을 중개하고 `WindowHost`가 창·패널의 포커스를 관리한다. | 요청과 응답은 해당 활성화에서만 유효하다. 포커스는 현재 창과 사용자 동작을 기준으로 판단한다. | 마이크 제한 안내, 녹음 표시와 텍스트 입력 패널 |

## macOS 연동과 상태 소유권

다음은 장기 설계에서 `shell-app`과 `shell-core`가 모듈과 나누어 맡을 일이다.

| 경계 | 셸이 관리하는 것 | 모듈이 관리하는 것 |
| --- | --- | --- |
| 앱과 설정 | `NSApplication`, `NSStatusItem` 하나, 로그인 시 실행, 종료, 공용 설정과 모듈별 저장 범위, 설치·활성화와 키 배정 | 받아쓰기 내보내기 대상 등 `ModuleId`별로 분리된 기능 설정과 검증 규칙 |
| 입력 | 전역 조합의 OS 등록·충돌 처리, 활성 창 입력과 편집기·입력기(IME) 우선순위 | 기본 조합과 필요한 이벤트 선언, 누름 길이·횟수 판정, 씬 목적지 결정 |
| 공용 창과 패널 | `NSWindow`와 사이드바, 선택 모듈, 현재 장착한 표시 대상, `NSPanel` 생성·해제, 포커스 | 본문·패널에 표시할 내용, 씬 내부 경로와 초안, 녹음 세션과 결과 |
| 권한과 작업 | 앱 번들의 마이크 사용 설명, 권한 확인·요청 중개, 기능별 제한 표시 | 마이크 스트림, 모델 준비·추론, 파일 저장과 재시도, 작업 취소와 자원 해제 |

`SurfaceKind::Content`는 공용 창 본문에 장착하고 `SurfaceKind::Panel`은 셸이 만든 보조 패널에 장착한다. **어디에 보일지**와 **포커스를 옮겨도 될지**는 별도로 결정한다.

| 표시 정책 | 공용 창 본문 | 보조 패널 |
| --- | --- | --- |
| `DisplayPolicy::KeepFocus` | 현재 활성 앱과 포커스를 바꾸지 않는다. 창이 숨겨져 있으면 씬 모듈은 경로만 기억하고 셸은 창을 열거나 선택 모듈을 바꾸지 않는다. | 녹음 상태를 비활성 패널로 표시할 수 있다. 기존 앱이 키 입력을 계속 받는다. |
| `DisplayPolicy::RequestFocus` | 셸이 사용자의 열기 요청을 확인한 뒤 해당 본문을 앞에 표시할 수 있다. | 셸이 텍스트 입력 요청을 확인한 뒤 입력 필드로 포커스를 옮길 수 있다. |

한 프로세스를 공유하므로 모듈 해제는 작업과 자원을 정리하는 경계다. 프로세스 자체의 장애까지 격리하지는 않는다.

## 두 프로토타입에서 옮길 기능

| 대상 | 현재 독립 앱의 동작 | 통합 목표 |
| --- | --- | --- |
| [받아쓰기](https://github.com/s12171934/mac-dictation-toggle) | `crates/mac-dictation/src/macos.rs`의 `Runtime`이 메뉴와 입력 패널을 연결한다. `HoldGesture`는 길게 누르면 녹음을 시작하고 떼면 끝내며, 짧게 두 번 누르면 한 줄 입력창을 연다. | 모듈에 제스처 판정, `AudioCapture`, `LocalTranscriber`, `ExportPipeline`을 연결한다. 셸은 `Press`와 `Release`를 보존한다. `FloatingPanel`의 녹음 표시와 `prompt_text_input`의 입력란은 셸의 AppKit 어댑터로 옮긴다. |
| [씬 전환](https://github.com/s12171934/mac-input-scenes) | `src/main.rs`의 `eframe` 앱에서 사이드바와 활성 창 단축키 `⌘1·⌘2·⌘3`로 홈·상세·설정을 오간다. `AppState`가 초안을 유지하고 `CommandInput`이 한국어 명령을 별도 스레드에서 분류한다. | 모듈로 `Screen`, 초안, 이동 규칙과 `Classifier`를 추출한다. 셸의 AppKit 어댑터가 한 본문 안에서 초안 편집·미리보기·씬 설정과 명령 입력을 그린다. 씬의 ‘설정’은 모듈 내부 경로이며 셸 전체 설정과 구분한다. |

**입력 차이** — 현재 씬 앱의 `src/shortcuts.rs`는 한글 조합 중 일치한 단축키를 이벤트 목록에서 제거하고 이동은 실행하지 않는다. 통합 셸은 일반 텍스트와 IME 처리를 우선하며 조합 중에는 창 단축키를 소비하거나 예약하지 않는다. 확정 뒤 새로 누른 키로 이동한다. 이미 도착한 자연어 목적지는 조합을 마친 뒤 여전히 유효한 요청일 때만 적용한다.

**마이크 거부 시 포커스** — 현재 받아쓰기 앱은 마이크를 쓸 수 없으면 원인을 표시하고 한 줄 입력창으로 포커스를 옮긴다. 통합 앱은 오류와 ‘텍스트 입력’ 메뉴를 먼저 보여 준다. 사용자가 입력을 선택한 경우에만 모듈이 `RequestFocus`를 보낸다.

## 단계별 통합 통과 기준

### 현재 프로토타입의 공용 데이터

| 확인 방법 | 통과 조건 |
| --- | --- |
| 부팅과 재실행 | 내장 카탈로그 전체가 마켓플레이스에 보인다. 설치·활성 상태와 메뉴 순서는 복원되고, 현재 화면과 설정 선택은 홈과 기본 설정으로 돌아간다. 씬 초안은 복원되지 않는다. |
| 설치 → 활성화 → 비활성화 | 새로 설치한 모듈은 비활성으로 홈과 설정에 나타난다. 켜면 씬은 사이드바에, 받아쓰기는 툴바에 나타난다. 끄면 기능은 사라지고 홈과 설정에는 남는다. |
| 설정 변경 → 삭제 → 재실행 → 재설치 | 삭제한 모듈은 마켓플레이스에 미설치로 남고 홈과 설정에서 빠진다. 다시 설치하면 비활성 상태에서 이전 설정값을 확인할 수 있다. 씬을 다시 켜면 메뉴가 저장한 위치에 나타난다. |
| 메뉴 이동과 밝기별 색 변경 | 세 고정 항목도 옮길 수 있고 숨은 메뉴의 자리는 유지된다. 두 밝기의 색을 달리한 뒤 한쪽에서 **기본**을 선택하고 재실행해도 다른 밝기의 색은 유지된다. |

### Rust·AppKit 통합 목표

위의 화면·저장 규칙을 바탕으로 실제 모듈과 macOS 연동을 구현한 뒤 아래 항목을 확인한다.

| 단계 | 확인 방법 | 통과 조건 |
| --- | --- | --- |
| 1. 조립과 부팅 | 의존 그래프를 확인하고 미설치·비활성·활성 상태를 조합해 한 앱 번들을 실행한다. | 두 Rust 공통 크레이트에 AppKit 의존성이 없고 모듈끼리 참조하지 않는다. 메뉴 막대 항목과 공용 창은 하나씩이다. 유효한 모듈을 모두 등록한 뒤 설치·활성 상태인 모듈만 시작하며 성공한 인스턴스만 명령을 받는다. |
| 2. 받아쓰기 | 전역 단축키를 길게 눌렀다 떼고, 두 번 짧게 눌러 텍스트를 입력한 뒤 취소한다. 마이크 거부도 재현한다. | 길게 누르면 녹음이 한 번 시작되고 떼면 한 번 끝난다. 녹음 중 기존 포커스를 유지하고 입력 취소 후 패널이 닫힌다. 마이크를 거부해도 입력창이 자동으로 열리지 않으며 메뉴에서 텍스트 입력을 선택하면 입력란으로 포커스가 이동한다. |
| 3. 씬 전환 | 씬 내부 홈에서 한글 조합 중 `⌘2`를 누르고 확정한 뒤 새로 누른다. 상세와 씬 설정을 거쳐 초안으로 돌아온다. | 조합 중 키를 소비하지 않고 확정만으로 이동하지 않는다. 새 입력으로 상세에 이동하고 초안과 미리보기가 일치한다. 모호한 한국어 명령은 현재 화면을 유지한다. |
| 4. 동시 사용 | 공용 창을 숨기고 다른 앱에서 녹음하며 별도로 등록한 전역 명령으로 씬을 바꾼다. | 공용 창이 열리지 않고 전면 앱과 녹음 세션이 유지된다. 다시 씬 본문을 열면 바뀐 경로가 보인다. 마이크를 거부해도 씬 이동은 가능하다. |
| 5. 충돌과 종료 | 같은 조합을 두 모듈에 배정하고, 작업 중 모듈을 껐다 켠 뒤 이전 결과와 대체된 요청의 결과를 전달한다. | 기존 연결을 유지하고 충돌을 표시한다. 오래된 결과로 화면이 바뀌지 않는다. 재활성화 뒤 명령이 한 번만 전달되고 종료하면 키 등록과 마이크 스트림이 해제된다. |
| 6. 삭제와 재설치 | 작업 중인 모듈을 삭제하고 재설치한 뒤 다시 활성화한다. | 삭제 시 입력과 결과 전달을 끊고 단축키·패널·작업을 정리한다. 재설치만으로 인스턴스가 생기지 않는다. 다시 켜면 새 `ActivationId`로 이전 설정을 읽고 삭제 전 결과는 버린다. |
