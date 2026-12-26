.PHONY: build build-jar run run-d recalc

build:
	docker compose build

build-jar:
	cd bancho.jar/ && ./gradlew jar copyDeps

run:
	docker compose up

run-d:
	docker compose up -d

recalc:
	docker compose run --rm --remove-orphans server --recalc