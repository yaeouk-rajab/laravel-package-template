#!/usr/bin/env bash
# Installs the package into a fresh Laravel application, the way a consumer
# would, publishes its files with its install command and runs its migration.
#
# Usage:
#   install-smoke-test.sh archive              # `git archive` of HEAD: what a release ships
#   install-smoke-test.sh packagist <version>  # the published version from Packagist
#
# The package name is read from composer.json, so this keeps working after
# ./rename.sh. Replace the last checks when you replace the example code.
# LARAVEL (default ^13.0) picks the framework.
set -euo pipefail

mode="${1:?archive or packagist}"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck disable=SC2016 # $argv belongs to PHP
package="$(php -r 'echo json_decode(file_get_contents($argv[1]), true)["name"];' "$repo/composer.json")"
short="${package#*/}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fail() {
  echo "::error::$1"
  exit 1
}

echo "==> Creating a fresh Laravel application"
composer create-project --quiet --no-interaction --prefer-dist laravel/laravel "$work/app" "${LARAVEL:-^13.0}"
cd "$work/app"

case "$mode" in
  archive)
    mkdir "$work/package"
    git -C "$repo" archive HEAD | tar -x -C "$work/package"
    [ ! -e "$work/package/tests" ] || fail "tests/ leaked into the archive"
    composer config repositories.local \
      "{\"type\":\"path\",\"url\":\"$work/package\",\"options\":{\"symlink\":false,\"versions\":{\"$package\":\"99.0.0\"}}}"
    version=99.0.0
    ;;
  packagist) version="${2:?version required}" ;;
  *) fail "unknown mode: $mode" ;;
esac

echo "==> composer require $package:$version"
composer require --quiet --no-interaction --prefer-dist "$package:$version"

echo "==> Installing and migrating"
php artisan "$short:install" --no-interaction
[ -f "config/$short.php" ] || fail "the config was not published"
compgen -G "database/migrations/*_create_${short//-/_}_*" >/dev/null || fail "the migration was not published"
php artisan migrate --force --no-interaction
php artisan db:table "${short//-/_}_examples" >/dev/null || fail "the package's table was not created"
echo "==> PASS"
