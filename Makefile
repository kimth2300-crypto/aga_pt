DAYS ?= 14
DATE ?=

.PHONY: test test-logic preview detail validate run mac

# 맥 앱 빌드 → 자체 점검 → 응용 프로그램 폴더에 설치
mac:
	./scripts/install-mac.sh

# 아이폰 시뮬레이터에서 앱 실행
run:
	./scripts/run-sim.sh

# 전체 테스트 (콘텐츠 검사 포함)
test:
	cd FitCore && swift test

# 로직만 테스트 (콘텐츠 작성 중일 때)
test-logic:
	cd FitCore && swift test --skip ContentTests

# 2주 루틴 미리보기: make preview DATE=2026-09-14
preview:
	cd FitCore && swift run -q fitcore-preview $(DATE) --days $(DAYS)

# 운동 설명까지 전부: make detail DATE=2026-09-14 DAYS=1
detail:
	cd FitCore && swift run -q fitcore-preview $(DATE) --days $(DAYS) --detail

validate:
	cd FitCore && swift run -q fitcore-preview --validate
