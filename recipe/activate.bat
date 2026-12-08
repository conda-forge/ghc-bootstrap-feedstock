@echo on

REM Resolve the env root from this script's location (<env>\etc\conda\activate.d)
REM because CONDA_PREFIX can be empty when rattler-build activates build_env.
REM %~dp0 ends with a backslash.
set "_ghcb_env=%~dp0..\..\.."
if not exist "%_ghcb_env%\ghc-bootstrap\bin\ghc-pkg.exe" set "_ghcb_env=%CONDA_PREFIX%"

call "%_ghcb_env%\ghc-bootstrap\bin\ghc-pkg" recache
if errorlevel 1 (
  set "_ghcb_env="
  exit /b 1
)
set "_ghcb_env="
exit /b 0
