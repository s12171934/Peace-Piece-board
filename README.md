# mac-module-shell

두 macOS 프로토타입에서 검증한 기능을 하나의 앱에 모듈로 연결하는 셸 프로젝트다. 초기 설계는 Rust와 AppKit을 쓰고, Cargo 빌드에 포함된 모듈을 앱 시작 시 등록한다.

셸은 앱 실행, 메뉴 막대, 공용 창, 전역 단축키를 관리한다. 모듈은 기능별 상태, 설정, 화면과 입력 처리를 담당한다.

## 첫 모듈

- 전역 단축키에 따른 받아쓰기와 키보드 입력 전환을 검증한다. [mac-dictation-toggle](https://github.com/s12171934/mac-dictation-toggle)
- 지정 입력에 따른 창 내부 화면 전환을 검증한다. [mac-input-scenes](https://github.com/s12171934/mac-input-scenes)

## 설계 초안

- 셸과 모듈의 코드 배치, 책임, 통합 통과 기준을 정의한다. [셸 아키텍처](docs/architecture.md)
- 등록 정보, 명령 전달, 활성화와 해제의 인터페이스를 정의한다. [모듈 등록 계약](docs/module-contract.md)
