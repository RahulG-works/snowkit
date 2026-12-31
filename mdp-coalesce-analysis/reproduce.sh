#!/usr/bin/env bash
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_ZIP="${MDP_SOURCE_ZIP:-${BUNDLE_DIR}/source/mdp-coalesce-repo-main.zip}"
# In the snowkit repository the export sits one level up, at the repository root.
if [[ ! -f "${SOURCE_ZIP}" && -f "${BUNDLE_DIR}/../mdp-coalesce-repo-main.zip" ]]; then
  SOURCE_ZIP="${BUNDLE_DIR}/../mdp-coalesce-repo-main.zip"
fi
WORK_DIR="${1:-${BUNDLE_DIR}/reproduced}"
EXTRACT_ROOT="${WORK_DIR}/extracted"
PROJECT_ROOT="${EXTRACT_ROOT}/mdp-coalesce-repo-main"

if [[ ! -f "${SOURCE_ZIP}" ]]; then
  echo "Missing source archive: ${SOURCE_ZIP}" >&2
  exit 1
fi

mkdir -p "${EXTRACT_ROOT}" "${WORK_DIR}/inventory"
if [[ ! -d "${PROJECT_ROOT}" ]]; then
  unzip -q "${SOURCE_ZIP}" -d "${EXTRACT_ROOT}"
fi

export MDP_ANALYSIS_BASE="${WORK_DIR}"
export MDP_SOURCE_ZIP="${SOURCE_ZIP}"

ruby "${BUNDLE_DIR}/analyze.rb" > "${WORK_DIR}/analysis_run.out"
ruby "${BUNDLE_DIR}/check_selectors.rb" > "${WORK_DIR}/inventory/selector_check.txt"
ruby "${BUNDLE_DIR}/validate_inventory.rb" > "${WORK_DIR}/validation_run.out"
ruby "${BUNDLE_DIR}/generate_report.rb"
ruby "${BUNDLE_DIR}/generate_data_dictionary.rb"

printf '\nReproduction complete.\n'
printf 'Report: %s\n' "${WORK_DIR}/mdp-coalesce-repo-analysis.md"
printf 'Inventory: %s\n' "${WORK_DIR}/inventory"
printf 'Validation: %s\n' "${WORK_DIR}/inventory/validation_results.json"
printf 'The supplied inventory was not overwritten. Coalesce and Snowflake runtime checks were not executed.\n'