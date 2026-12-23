.PHONY: up start stop down destroy build install composer restart logs ps sh migrate fresh seed artisan test pint

up: build install
	docker compose up -d

start:
	docker compose up -d

stop:
	docker compose stop

down:
	docker compose down

destroy:
	docker compose down -v

build:
	HOST_UID=$$(id -u) HOST_GID=$$(id -g) docker compose build

# vendor/ is a named volume (see compose.yaml), so dependencies are installed inside the container.
install:
	docker compose run --rm --no-deps api composer install --no-interaction

composer:
	docker compose exec api composer $(ARGS)

restart:
	docker compose restart

logs:
	docker compose logs -f

ps:
	docker compose ps

sh:
	docker compose exec api bash

migrate:
	docker compose exec api php artisan migrate

fresh:
	docker compose exec api php artisan migrate:fresh

seed:
	docker compose exec api php artisan db:seed

artisan:
	docker compose exec api php artisan $(ARGS)

test:
	docker compose exec api php artisan test --compact $(ARGS)

pint:
	docker compose exec api vendor/bin/pint $(ARGS)
