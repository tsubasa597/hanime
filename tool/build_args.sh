#!/usr/bin/env bash
# Version flags for `flutter build`: tag v1.2.3 → --build-name=1.2.3;
# the CI run number is the build number. Elsewhere pubspec's version stays.
args="--build-number=${GITHUB_RUN_NUMBER:-1}"
if [[ "${GITHUB_REF_TYPE:-}" == tag && "${GITHUB_REF_NAME:-}" == v* ]]; then
  args+=" --build-name=${GITHUB_REF_NAME#v}"
fi
echo "$args"
