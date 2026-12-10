#!/usr/bin/env bash

# Resolve the env root from this script's location (<env>/etc/conda/activate.d)
# instead of CONDA_PREFIX, which is empty when rattler-build activates build_env
# on win-64. Fall back to CONDA_PREFIX when the location is unknown (non-bash).
_ghcb_src="${BASH_SOURCE-}"
_ghcb_env=""
if [ -n "${_ghcb_src}" ]; then
  _ghcb_env="$(cd "$(dirname "${_ghcb_src}")/../../.." 2>/dev/null && pwd)"
fi
if [ -z "${_ghcb_env}" ]; then
  _ghcb_env="${CONDA_PREFIX-}"
fi
"${_ghcb_env}/ghc-bootstrap/bin/ghc-pkg" recache
_ghcb_rc=$?
unset _ghcb_src _ghcb_env
# Keep ghc-pkg's status as this script's status (works sourced or executed).
[ "${_ghcb_rc}" -eq 0 ]
