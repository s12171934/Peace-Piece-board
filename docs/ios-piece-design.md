# peace piece 아이폰 보드와 피스 설계

이 문서는 아이폰용 보드의 설계 초안이다. 현재 macOS 보드는 피스 저장소의 기본 브랜치를 검증하고 모듈이 GitHub 릴리스로 배포한 `.dylib`를 받는다(없으면 Cargo로 소스를 빌드한다). 로컬 서명한 뒤 로드해 피스의 AppKit `NSView`를 장착한다. 아이폰용 앱과 아래의 iOS 피스 실행 방식은 구현 전이다. [현재 macOS 피스 계약](module-contract.md#피스-저장소-선언)

## 아이폰에서 사용할 수 있는 UI와 기능

| 방식 | 피스 본문과 기능 | 추가 및 업데이트 |
| --- | --- | --- |
| 웹 피스 | 보드의 `WKWebView`에서 HTML·CSS·JavaScript를 실행한다. 웹뷰가 지원하는 웹 기능을 사용할 수 있다. | **둘러보기**에서 저장소 주소로 등록하고, 호환되는 웹 패키지를 설치한다. 앱 설치 후에도 피스 버전을 업데이트할 수 있다. |
| 앱에 포함한 네이티브 피스 | 피스가 만든 SwiftUI·UIKit 화면을 장착한다. 파일 선택기, 공유 시트, 카메라 등 필요한 iOS 기능을 앱 권한과 함께 사용한다. | 별도 저장소의 Swift Package를 배포 빌드에 포함한다. 네이티브 피스를 새로 추가하거나 코드를 바꾸려면 앱을 업데이트한다. |
| 보드가 그리는 공용 UI | 피스 이름, 아이콘, 표시 여부, 스위치 설정 선언을 읽어 보드가 SwiftUI로 목록과 설정을 그린다. 웹 피스도 이 화면을 사용한다. | 등록·설치 정보와 사용자 설정을 바탕으로 갱신한다. |

iOS는 실행 코드에 Apple의 서명을 요구하며, 앱에 포함한 프레임워크의 코드 서명을 검증한다. macOS용 `aarch64-apple-darwin` 빌드와 AppKit 화면을 아이폰에서 그대로 사용할 수 없다. Rust의 플랫폼 독립 로직은 필요하면 iOS용으로 빌드해 네이티브 피스에 링크하고, 화면 어댑터는 SwiftUI나 UIKit으로 작성한다. [iOS 앱 코드 서명](https://support.apple.com/guide/security/app-code-signing-process-sec7c917bf14/web) · [SwiftUI와 UIKit 통합](https://developer.apple.com/documentation/swiftui/uikit-integration)

## 보드와 피스의 책임

- **보드**는 홈, 둘러보기, 설정, 아이폰용 탐색, 피스 목록과 수명 주기, 테마 및 공용 설정 UI를 관리한다. 피스가 사이드바 표시를 선언했을 때만 보드가 노출 여부 스위치를 제공한다. 아이폰에서는 이 설정을 피스의 빠른 탐색 목록에 적용할 수 있다.
- **피스**는 자체 화면, 작업 흐름, 기능 데이터와 설정의 의미를 소유한다. 보드의 공용 코드에는 특정 피스의 화면이나 기능 구현을 넣지 않는다.
- **앱 배포 구성**은 네이티브 피스의 패키지와 공개 진입점을 연결한다. 보드가 공용 인터페이스로 피스를 열면 각 패키지가 자기 화면을 만든다. 네이티브 피스가 포함된 배포본도 홈은 설치한 피스만 표시한다. [Xcode의 Swift Package 의존성](https://developer.apple.com/documentation/xcode/adding-package-dependencies-to-your-app)

보드는 시스템·밝게·어둡게 모드와 현재의 `appearance`, `background`, `secondary`, `accent` 값을 관리한다. 내장 피스에는 SwiftUI 환경으로 팔레트를 전달할 수 있다. 웹 피스에는 보드가 CSS 변수 등의 표시값을 적용한다. 화면 색상을 전달하는 기능에 파일 경로, 사용자 데이터 또는 iOS API 호출 통로를 포함하지 않는다.

## 피스 저장소 선언 초안

기존 `piece.json`의 `id`, `title`, `version`, `presentation`을 두 플랫폼에서 공유할 수 있다. 아래 예시는 macOS 런타임이 있는 피스에 아이폰 웹 진입점을 추가하는 초안이다. `ios.web`은 새로 제안하는 필드이며 현재 macOS 설치기가 요구하는 `entryPoint`와 실행 파일 선언(`runtimeRelease`·`runtimeBuild`)은 기존 형식으로 작성했다.

```json
{
  "schemaVersion": 1,
  "id": "example-piece",
  "title": "예시 피스",
  "version": "0.1.0",
  "entryPoint": "src/lib.rs",
  "runtimeBuild": { "manifestPath": "Cargo.toml" },
  "ios": { "web": { "entryPoint": "web/index.html" } },
  "presentation": {
    "sidebar": { "icon": "doc.text.magnifyingglass", "visibleByDefault": true },
    "settings": [{ "key": "showDetails", "title": "상세 표시", "defaultValue": true }]
  }
}
```

`ios.web.entryPoint`는 검증한 커밋의 `web/` 아래에 있는 HTML 파일을 가리킨다. 아이폰은 호환되는 웹 진입점이 있는 저장소에 웹 피스 설치를 제공한다. 네이티브 피스의 설치 가능 여부는 앱에 포함된 패키지 목록으로 판단한다. [현재 선언 형식](module-contract.md#피스-저장소-선언)

초기 웹 피스는 기본 브랜치에 있는 HTML·CSS·JavaScript 및 리소스를 그대로 패키징한다. 별도 프런트엔드 빌드가 필요한 피스의 경우, 검증된 커밋으로 CI에서 웹 산출물을 만들고 커밋·버전·무결성 정보를 연결하는 방식도 가능하다. 아이폰 보드가 로컬에서 Cargo나 npm을 실행하는 단계는 웹 피스 설치에 필요하지 않다.

## 웹 피스의 설치와 수명 주기

1. **등록** — 둘러보기에서 GitHub 저장소 주소를 입력한다. 앱 배포 시에는 보드가 제공하는 카탈로그와 주소를 연결한다. 등록 정보와 설치 상태는 각각 저장한다.
2. **검증** — 저장소의 기본 브랜치가 가리키는 커밋을 기준으로 `piece.json`과 웹 리소스를 검사한다. 선언 형식, 피스 ID, 버전, iOS 진입점, 상대 경로와 파일 종류를 확인한다. 패키지의 경로는 웹 리소스 디렉터리 안에서 해석하고 심볼릭 링크를 거부한다. 이미 등록한 ID는 원래 저장소와 연결한다. 카탈로그로 제공하는 버전의 검토 여부도 설치 전에 확인한다.
3. **설치** — 검증한 커밋의 웹 자료를 앱 컨테이너에 준비한다. 진입점이 준비되고 패키지 검사가 끝나면 그 버전을 설치 상태로 반영한다. 홈에 추가된 피스는 꺼짐으로 시작한다.
4. **켜기와 열기** — 켜기는 피스를 사용 가능한 상태로 바꾼다. 열기는 설치한 버전의 진입점을 `WKWebView`에 장착한다. 로컬 웹 리소스 읽기 범위는 해당 패키지 폴더로 잡고, 외부 이동과 리소스 요청의 허용 범위를 정한다. 본문 탐색을 제어하는 정책과 리소스 요청 정책은 각각 적용한다. [WKWebView](https://developer.apple.com/documentation/webkit/wkwebview) · [로컬 파일 읽기 범위](https://developer.apple.com/documentation/webkit/wkwebview/loadfileurl(_:allowingreadaccessto:))
5. **끄기와 설치 해제** — 끄면 열린 세션을 닫고 빠른 탐색에서 숨긴다. 홈의 설치 목록에는 남는다. 설치 해제는 내려받은 패키지를 제거한다. 피스별로 보존하는 설정과 작업 데이터는 패키지와 별도로 관리한다. 설치 해제 후 저장소 등록도 해제할 수 있다. 웹 저장소와 작업 데이터의 보존 범위는 피스를 제공하기 전에 정한다.

### 수동 및 자동 업데이트

수동 확인과 자동 확인은 같은 버전 규칙을 쓴다. 설치 버전과 원격 `piece.json`의 `0.0.0` 형식 버전을 비교할 때 세 부분을 앞에서부터 각각 숫자로 비교한다. 예를 들어 `0.0.10`은 `0.0.9`보다 높다. 동일 버전의 커밋이 바뀌어도 업데이트하지 않는다. 더 높은 호환 버전의 패키지가 준비되고 검증되면 현재 피스를 닫은 뒤 교체한다. 검증, 다운로드, 설치가 실패하면 기존 설치로 계속 열 수 있다.

자동 확인은 앱을 열거나 포그라운드로 돌아왔을 때 마지막 확인 시각을 기준으로 수행할 수 있다. 추후 iOS 백그라운드 작업을 사용하면 시스템이 실제 실행 시점을 정하므로, macOS 앱의 실행 중 1시간 주기를 아이폰의 백그라운드에서도 보장할 수 없다. [iOS 백그라운드 작업의 실행 시각](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate)

네이티브 피스는 배포본에 포함된 패키지 버전을 표시한다. 사용자는 보드에서 피스를 켜고 끄거나 홈에서 제거할 수 있다. 네이티브 실행 코드의 교체는 새 앱 버전 설치로 이뤄진다.

## 네이티브 기능과 권한의 경계

| 요청 | 아이폰 보드의 처리 |
| --- | --- |
| 피스 아이콘, 이름, 설정 스위치를 네이티브로 표시 | 보드가 선언의 값과 타입을 읽고 자체 화면에 표시한다. 피스가 임의 SwiftUI·UIKit 코드를 주입하는 인터페이스는 두지 않는다. |
| 웹 피스에서 표준 웹 기능 사용 | `WKWebView`와 iOS 버전이 지원하는 웹 API 범위에서 동작한다. |
| 웹 피스의 요청으로 iOS 파일 선택기, 카메라 또는 공유 기능을 직접 호출 | 피스 전용으로 네이티브 기능을 연결하려면 Apple 사전 허가 범위를 확인한다. 앱이 피스에 데이터나 개인정보 권한을 제공하는 경우에는 관련 요청마다 사용자에게 명시적 동의를 받는다. |
| 네이티브 피스에서 카메라 같은 기능 사용 | 앱에 포함된 피스가 iOS의 공개 API를 사용한다. 앱에 해당 사용 목적을 선언하고, 필요한 경우 시스템 권한을 사용자에게 요청한다. |

`WKWebView`는 JavaScript 메시지를 앱 코드로 전달할 수 있다. App Store 지침 4.7.2는 사전 허가 없이 외부 피스에 네이티브 API 또는 기술을 노출하는 것을 제한한다. JSON으로 명령을 선언하거나 피스와 보드 사이에 메시지 통로를 사용해도, 외부 피스가 그 통로로 iOS 기능을 호출한다면 같은 기준을 검토해야 한다. [WebKit 메시지 인터페이스](https://developer.apple.com/documentation/webkit/wkscriptmessagehandler) · [App Store 심사 지침 4.7.2–4.7.3](https://developer.apple.com/app-store/review/guidelines/#4.7.2) · [카메라 및 마이크 권한](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)

## App Store 배포와 심사

지침 2.5.2는 앱 기능을 추가·변경하는 코드의 다운로드·설치·실행을 원칙적으로 제한한다. 지침 4.7은 HTML5·JavaScript 미니 앱 등 정해진 유형의 소프트웨어를 앱에서 제공할 수 있도록 하며, 보드 배포자는 제공하는 피스의 지침 준수를 책임진다. [App Store 심사 지침 2.5.2](https://developer.apple.com/app-store/review/guidelines/#2.5.2) · [App Store 심사 지침 4.7](https://developer.apple.com/app-store/review/guidelines/#third-party-software)

| 지침 | iOS 보드에 반영할 항목 |
| --- | --- |
| 4.7.1 | 개인정보 지침을 따르고, 부적절한 콘텐츠를 걸러내는 방법과 신고·대응 및 악성 사용자 차단 수단을 마련한다. 디지털 상품이나 서비스를 판매한다면 3.1도 적용한다. |
| 4.7.2 | 외부 피스에 네이티브 플랫폼 API 또는 기술을 제공하려면 Apple의 사전 허가를 받는다. |
| 4.7.3 | 개별 피스와 데이터나 개인정보 관련 권한을 공유할 때마다 명시적 동의를 받는다. |
| 4.7.4 | 제공하는 피스의 메타데이터와 각 피스로 연결되는 유니버설 링크가 있는 목록을 운영한다. |
| 4.7.5 | 앱의 연령 등급을 초과하는 피스를 식별하고, 확인되거나 선언된 연령을 바탕으로 미성년자의 접근을 제한한다. |

공개 배포용 설계에서는 피스 카탈로그에 등록된 저장소와 검토한 버전을 연결한다. 주소 입력은 유지하면서 검토를 마친 피스를 둘러보기와 유니버설 링크로 제공하고, 설치나 업데이트에 사용할 버전도 카탈로그에서 확인한다. 심사 메모에는 등록부터 실행까지의 경로, 제공하는 피스의 목록, 개인정보와 권한의 흐름을 안내한다. [App Store 심사 준비](https://developer.apple.com/app-store/review/) · [유니버설 링크의 도메인 연동](https://developer.apple.com/documentation/xcode/supporting-associated-domains)

## 첫 구현과 확인 범위

1. SwiftUI 아이폰 보드에서 내장 피스 없이 홈, 둘러보기, 설정을 연다. 피스 목록에서 공용 아이콘·설정·테마가 표시되는지 확인한다.
2. 테스트용 정적 웹 피스 한 개를 별도 저장소에 두고, 기본 브랜치의 선언 검증부터 설치·열기·끄기·설치 해제까지 실제 아이폰에서 확인한다.
3. 동일·하위 버전 거절, 숫자 버전 비교, 활성 세션 종료 후 업데이트, 설치 실패 시 기존 버전 재실행, 앱 재실행 후 등록·설정 보존을 확인한다. 앱에서 피스별 파일이나 저장소가 의도한 범위로 분리되는지도 확인한다.
4. 네이티브 UI 사용 사례가 필요해지면 별도 Swift Package로 만든 피스가 공용 진입점을 통해 화면을 장착하는지 확인한다. HTML 리뷰를 옮길 때는 AppKit 화면과 macOS 파일·폴더 선택 흐름을 iOS에 맞춰 설계하고, 공유 가능한 댓글 모델과 웹 UI의 범위를 검증한다.
5. 공개 배포 전에 카탈로그, 유니버설 링크, 심사 설명과 4.7 요구 사항을 실제 흐름에서 확인한다. 외부 테스터를 초대하는 경우 TestFlight 베타 심사도 감안한다. [TestFlight 외부 테스터 안내](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
