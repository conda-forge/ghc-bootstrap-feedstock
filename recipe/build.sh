#!/usr/bin/env bash
set -eu

update_settings() {
  if [[ "${target_platform}" == "osx-"* ]]; then
    settings_file="${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/lib/settings
    iconv_aliases="-Wl,-alias,_libiconv,_iconv"
    iconv_aliases="${iconv_aliases} -Wl,-alias,_libiconv_open,_iconv_open"
    iconv_aliases="${iconv_aliases} -Wl,-alias,_libiconv_close,_iconv_close"

    # On occasion, the build_prefix was hardcoded
    perl -i -pe 's#($ENV{BUILD_PREFIX}|$ENV{PREFIX})/bin/##' "${settings_file}"
    
    # Add PREFIX conda libs
    perl -i -pe "s#(C compiler link flags\", \")([^\"]*)#\1\2 -L\\\$topdir/../../../../lib -Wl,-rpath,\\\$topdir/../../../../lib ${iconv_aliases} -liconv#" "${settings_file}"
    perl -i -pe "s#(ld flags\", \")([^\"]*)#\1\2 -L\\\$topdir/../../../../lib ${iconv_aliases} -liconv#" "${settings_file}"

    # We seem to need the Apple ar/ranlib
    perl -i -pe "s#(ar command\", \").*\"#\1/usr/bin/ar\"#" "${settings_file}"
    perl -i -pe "s#(ranlib command\", \").*\"#\1/usr/bin/ranlib\"#" "${settings_file}"

    if [[ "${target_platform}" == "osx-arm64" ]]; then
      # arm64 macOS starts at 11.0
      perl -i -pe "s#(C compiler flags\", \")([^\"]*)\"#\1\2 -mmacosx-version-min=11.0\"#" "${settings_file}"
      perl -i -pe "s#(C compiler link flags\", \")([^\"]*)\"#\1\2 -mmacosx-version-min=11.0\"#" "${settings_file}"
    fi

  elif [[ "${target_platform}" == "linux-aarch64" ]]; then
    settings_file="${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/lib/settings
    settings_topdir="\\\$topdir/../../../.."
    settings_private="\\\$topdir/private"
    settings_sysroot="${settings_topdir}/aarch64-conda-linux-gnu/sysroot"

    # On occasion, the build_prefix was hardcoded
    perl -i -pe 's#($ENV{BUILD_PREFIX}|$ENV{PREFIX})/bin/##g' "${settings_file}"

    # Add conda libs. User programs get the glibc shim as a STATIC archive by full
    # path (never the .so: no DT_NEEDED, no rpath into the private dir). The settings
    # link flags come before the objects on the gcc line, so the single-member
    # archive is wrapped in --whole-archive instead of relying on link order.
    # rpath-link (link-time only) lets ld resolve libghc_glibc_compat.so, which
    # ghc's own libHSbase.so needs.
    perl -i -pe "s#(C compiler link flags\", \")([^\"]*)\"#\1\2 -Wl,-L${settings_topdir}/lib -Wl,-rpath,${settings_topdir}/lib -Wl,-rpath-link,${settings_topdir}/lib -Wl,-rpath-link,${settings_private} -Wl,--whole-archive,${settings_private}/libghc_glibc_compat.a,--no-whole-archive\"#g" "${settings_file}"
    perl -i -pe "s#(ld flags\", \")([^\"]*)\"#\1\2 -L${settings_topdir}/lib -rpath ${settings_topdir}/lib -rpath-link ${settings_topdir}/lib\"#g" "${settings_file}"

    # Add sysroot headers. No sysroot lib dirs as -L in the link flags: ghc's
    # in-process linker would dlopen the 2.17 sysroot libs (librt, ...) into a
    # process running on the host glibc. The conda gcc/ld find the sysroot libs
    # (libc.so script, libc_nonshared.a) through their built-in sysroot.
    perl -i -pe "s#(C compiler flags\", \")([^\"]*)\"#\1\2 -I${settings_sysroot}/usr/include\"#g" "${settings_file}"
    perl -i -pe "s#(C\+\+ compiler flags\", \")([^\"]*)\"#\1\2 -I${settings_sysroot}/usr/include\"#g" "${settings_file}"

    # Remove no-pie
    perl -i -pe "s#(compiler supports -no-pie\", \")[^\"]*\"#\1YES\"#g" "${settings_file}"

  elif [[ "${target_platform}" == "linux-"* ]]; then
    settings_file="${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/lib/settings

    # On occasion, the build_prefix was hardcoded
    perl -i -pe 's#($ENV{BUILD_PREFIX}|$ENV{PREFIX})/bin/##' "${settings_file}"

    # Fixing the sysroot
    compiling="--sysroot=\\\$topdir/../../../../x86_64-conda-linux-gnu/sysroot"
    compiling="${compiling} -isystem=\\\$topdir/../../../../x86_64-conda-linux-gnu/sysroot/usr/include -D_GNU_SOURCE"

    clang_linking="--sysroot=\\\$topdir/../../../../x86_64-conda-linux-gnu/sysroot"
    clang_linking="${clang_linking} -Wl,-L\\\$topdir/../../../../x86_64-conda-linux-gnu/lib"
    clang_linking="${clang_linking} -Wl,-L\\\$topdir/../../../../lib"

    ld_linking="--sysroot=\\\$topdir/../../../../x86_64-conda-linux-gnu/sysroot"
    ld_linking="${ld_linking} -L\\\$topdir/../../../../x86_64-conda-linux-gnu/lib"
    ld_linking="${ld_linking} -L\\\$topdir/../../../../lib"

    perl -i -pe "s#(C compiler flags\", \")#\1 ${compiling} #" "${settings_file}"
    perl -i -pe "s#(C\+\+ compiler flags\", \")#\1 ${compiling} #" "${settings_file}"
    perl -i -pe "s#(Haskell CPP flags\", \")#\1 ${compiling} #" "${settings_file}"
    perl -i -pe "s#(link flags\", \")#\1 ${clang_linking} #" "${settings_file}"
    perl -i -pe "s#(ld flags\", \")#\1 ${ld_linking} #" "${settings_file}"

  else
    settings_file="${PREFIX}"/ghc-bootstrap/lib/settings

    # Reassign mingw references to conda-forge Mingw
    perl -i -pe 's#\$topdir/../mingw//bin/(llvm-)?##' "${settings_file}"
    perl -i -pe 's#-I\$topdir/../mingw//include#-I\$topdir/../../Library/include#g' "${settings_file}"
    perl -i -pe 's#-L\$topdir/../mingw//lib#-L\$topdir/../../Library/lib#g' "${settings_file}"
    perl -i -pe 's#-L\$topdir/../mingw//x86_64-w64-mingw32/lib#-L\$topdir/../../Library/bin -L\$topdir/../../Library/x86_64-w64-mingw32/sysroot/usr/lib -Wl,-rpath,\$topdir/../../Library/x86_64-w64-mingw32/sysroot/usr/lib#g' "${settings_file}"

    # Add Windows-specific compiler flags to settings
    perl -i -pe 's/("C compiler command", ")([^"]*)"/\1x86_64-w64-mingw32-gcc.exe"/g' "${settings_file}"
    perl -i -pe 's/("C\+\+ compiler command", ")([^"]*)"/\1x86_64-w64-mingw32-g++.exe"/g' "${settings_file}"
    perl -i -pe 's/(CPP command", ")([^"]*)"/\1x86_64-w64-mingw32-gcc.exe"/g' "${settings_file}"
    perl -i -pe 's/("C compiler link flags", ")([^"]*)"/\1-fuse-ld=bfd -Wl,--enable-auto-import"/g' "${settings_file}"

    # Update GHC settings for Windows toolchain compatibility
    perl -i -pe 's/("ar command", ")([^"]*)"/\1x86_64-w64-mingw32-ar.exe"/g' "${settings_file}"
    perl -i -pe 's/("ar flags", ")([^"]*)"/\1qc"/g' "${settings_file}"
    perl -i -pe 's/("ar supports -L", ")([^"]*)"/\1NO"/g' "${settings_file}"

    # Configure ranlib
    perl -i -pe 's/("ranlib command", ")([^"]*)"/\1x86_64-w64-mingw32-ranlib.exe"/g' "${settings_file}"

    # Force use of GNU ld instead of lld to avoid relocation type 0xe errors
    perl -i -pe 's/("Merge objects command", ")([^"]*)"/\1x86_64-w64-mingw32-ld.exe"/g' "${settings_file}"
    perl -i -pe 's/("Merge objects flags", ")([^"]*)"/\1-r"/g' "${settings_file}"
    perl -i -pe 's/("Merge objects supports response files", ")([^"]*)"/\1YES"/g' "${settings_file}"

    # Remove clang compiler options
    perl -i -pe 's/--rtlib=compiler-rt//g' "${settings_file}"
    perl -i -pe 's/-Qunused-arguments//g' "${settings_file}"
    perl -i -pe 's/--target=([^ ]*)//g' "${settings_file}"

    # Wrap windres
    perl -i -pe 's#("windres command", ")[^"]*"#\1\$topdir/../bin/windres.bat"#g' "${settings_file}"
  fi
}

fine_tune_linux_rpaths() {
  # Fine-tune RPATHs
  for dir in \
    "${PREFIX}"/ghc-bootstrap/bin \
    "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/bin \
    ; do

    if [[ "${dir}" == "${PREFIX}"/ghc-bootstrap/bin ]]; then
      rpath_str="../.."
    elif [[ "${dir}" == "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/bin ]]; then
      rpath_str="../../../.."
    else
      rpath_str="../../../../.."
    fi

    find "${dir}" -maxdepth 1 -type f \( -executable -o -name "*.so" \) | while read -r binary; do
      if (file "${binary}" | grep -q "ELF") >& /dev/null; then
        echo -n "["
        echo -n "$(basename "${binary}")"

        base_dir="$(dirname "${binary}")"

        needed_libs=$(readelf -d "${binary}" | grep "NEEDED" | grep -o '\[.*\]' | tr -d '[]')

        need_conda_lib=0
        need_prefix_lib=0
        need_haskell_lib=0
        need_private=0
        while IFS= read -r lib; do
          [[ -z "${lib}" ]] && continue

          # glibc-family libraries come from the host system at runtime; the
          # build sysroot (glibc 2.17) must never end up in the runtime rpath
          case "${lib}" in
            libc.so.*|libm.so.*|libdl.so.*|libpthread.so.*|librt.so.*|libutil.so.*|\
            libresolv.so.*|libnsl.so.*|libanl.so.*|libcrypt.so.*|libmvec.so.*|ld-linux*)
              continue
              ;;
          esac

          if select_path="x86_64-conda-linux-gnu/lib" \
            && [[ -f "${PREFIX}/${select_path}/${lib}" ]]; then
              (cd "${base_dir}" && ls "${rpath_str}/${select_path}/${lib}" | grep -q "${lib}") && need_conda_lib=1
          elif select_path="ghc-bootstrap/lib/private" \
            && [[ -f "${PREFIX}/${select_path}/${lib}" ]]; then
               (cd "${base_dir}" && ls "${rpath_str}/${select_path}/${lib}" | grep -q "${lib}") && need_private=1
          elif select_path="ghc-bootstrap/lib/ghc-${PKG_VERSION}/lib/x86_64-linux-ghc-${PKG_VERSION}" \
            && [[ -f "${PREFIX}/${select_path}/${lib}" ]]; then
              (cd "${base_dir}" && ls "${rpath_str}/${select_path}/${lib}" | grep -q "${lib}") && need_haskell_lib=1
          elif select_path="lib" \
            && [[ -f "${PREFIX}/${select_path}/${lib}" ]]; then
              (cd "${base_dir}" && ls "${rpath_str}/${select_path}/${lib}" | grep -q "${lib}") && need_prefix_lib=1
          fi

          if [[ ${need_private} == 0 ]] && [[ ${need_haskell_lib} == 0 ]] && [[ ${need_prefix_lib} == 0 ]] && [[ ${need_conda_lib} == 0 ]]; then
            echo -n "DBG: NEEDED lib ${lib} - NOT FOUND"
            exit 1
          fi
        done <<< "$needed_libs"

        if (ldd "${binary}" | grep -q "libgcc_s.so.1" 2>/dev/null) && ! (readelf -d "${binary}" | grep -q "libgcc_s.so.1" 2>/dev/null); then
          need_conda_lib=1
        fi

        rpath=""
        [[ $need_conda_lib == 1 ]]         && rpath="${rpath:+$rpath:}\$ORIGIN/$rpath_str/x86_64-conda-linux-gnu/lib"
        [[ $need_private == 1 ]]           && rpath="${rpath:+$rpath:}\$ORIGIN/$rpath_str/ghc-bootstrap/lib/private"
        [[ $need_haskell_lib == 1 ]]       && rpath="${rpath:+$rpath:}\$ORIGIN/$rpath_str/ghc-bootstrap/lib/ghc-${PKG_VERSION}/lib/x86_64-linux-ghc-${PKG_VERSION}"
        [[ $need_prefix_lib == 1 ]]        && rpath="${rpath:+$rpath:}\$ORIGIN/$rpath_str/lib"

        current_rpath=$(patchelf --print-rpath "${binary}" 2>/dev/null || echo "")

        # Removing the RPATH damages ghc-pkg and hc-iserv-dyn-ghc
        patchelf --force-rpath --set-rpath "${rpath}${current_rpath:+:$current_rpath}" "${binary}"

        echo -n "]"
      fi
    done
  done
}

# linux-64: the centos7 bindist runs against the host glibc, so the package must
# not need anything newer than glibc 2.17 (the __glibc >= 2.17 contract)
check_glibc_2_17() {
  local f glibc_check_failed=0
  while read -r f; do
    if file "${f}" | grep -q ELF; then
      if readelf --dyn-syms -W "${f}" 2>/dev/null | grep -Eq 'GLIBC_2\.(1[89]|2[0-9]|3[0-9])'; then
        echo "ERROR: ${f} still references glibc newer than 2.17"
        readelf --dyn-syms -W "${f}" 2>/dev/null | grep -E 'GLIBC_2\.(1[89]|2[0-9]|3[0-9])' || true
        glibc_check_failed=1
      fi
    fi
  done < <(find "${PREFIX}/ghc-bootstrap" -type f)
  if [[ "${glibc_check_failed}" != "0" ]]; then
    exit 1
  fi
  echo "glibc 2.17 compatibility check passed"
}

# The ghc loader would dlopen the glibc 2.17 sysroot librt/libdl named by unix's
# extra-libraries; extra-ghci-libraries replaces extra-libraries for the interpreter only.
add_unix_ghci_libraries() {
  local pkgdb="${PREFIX}/ghc-bootstrap/lib/ghc-${PKG_VERSION}/lib/package.conf.d"
  local f n=0
  for f in "${pkgdb}"/unix-*.conf "${pkgdb}"/unix-*.conf.copy; do
    [[ -f "${f}" ]] || continue
    if ! grep -q '^extra-ghci-libraries:' "${f}"; then
      perl -i -pe 's/^(extra-libraries:.*)$/$1\nextra-ghci-libraries: util/' "${f}"
    fi
    grep -q '^extra-ghci-libraries: util' "${f}" || { echo "ERROR: no extra-ghci-libraries in ${f}"; exit 1; }
    n=$((n + 1))
  done
  if [[ "${n}" == "0" ]] || ! compgen -G "${pkgdb}/unix-*.conf" > /dev/null; then
    echo "ERROR: no unix-*.conf found in ${pkgdb}"
    exit 1
  fi
}

# ghc-prim's extra-libraries c/m send the loader to the sysroot libc.so script, extra-ghci-libraries: util keeps it off;
# ghc-bignum's gmp: the loader only searches the package's own dirs, so add the conda lib dir.
add_prim_bignum_ghci_fixes() {
  local pkgdb="${PREFIX}/ghc-bootstrap/lib/ghc-${PKG_VERSION}/lib/package.conf.d"
  local f n=0
  for f in "${pkgdb}"/ghc-prim-*.conf "${pkgdb}"/ghc-prim-*.conf.copy; do
    [[ -f "${f}" ]] || continue
    echo "${f##*/}: $(grep '^extra-libraries:' "${f}" || true)"
    if grep -E '^extra-libraries:' "${f}" | grep -Eq '[[:space:]:](c|m)([[:space:]]|$)' \
       && ! grep -q '^extra-ghci-libraries:' "${f}"; then
      perl -i -pe 's/^(extra-libraries:.*)$/$1\nextra-ghci-libraries: util/' "${f}"
    fi
    n=$((n + 1))
  done
  if [[ "${n}" == "0" ]] || ! compgen -G "${pkgdb}/ghc-prim-*.conf" > /dev/null; then
    echo "ERROR: no ghc-prim-*.conf found in ${pkgdb}"
    exit 1
  fi

  n=0
  for f in "${pkgdb}"/ghc-bignum-*.conf "${pkgdb}"/ghc-bignum-*.conf.copy; do
    [[ -f "${f}" ]] || continue
    echo "${f##*/}: $(grep '^extra-libraries:' "${f}" || true)"
    grep -A2 '^dynamic-library-dirs:' "${f}" || { echo "ERROR: no dynamic-library-dirs in ${f}"; exit 1; }
    if ! grep -q '[$]{pkgroot}/[.][.]/[.][.]/[.][.]/[.][.]/lib' "${f}"; then
      perl -i -pe 's|^(dynamic-library-dirs:.*)$|$1 \${pkgroot}/../../../../lib|' "${f}"
    fi
    grep -q '[$]{pkgroot}/[.][.]/[.][.]/[.][.]/[.][.]/lib' "${f}" || { echo "ERROR: conda lib dir missing in ${f}"; exit 1; }
    n=$((n + 1))
  done
  if [[ "${n}" == "0" ]] || ! compgen -G "${pkgdb}/ghc-bignum-*.conf" > /dev/null; then
    echo "ERROR: no ghc-bignum-*.conf found in ${pkgdb}"
    exit 1
  fi
}

unset build_alias
unset host_alias

# Create directories for binaries and logs
mkdir -p "${PREFIX}"/ghc-bootstrap "${SRC_DIR}"/_logs

# Install bootstrap GHC - Set conda platform moniker (we only download non-unix in separate directory)
if [[ ! -d bootstrap-ghc ]]; then
  # Correct the libc.so script to avoid trying to load /lib64/libc.so.6
  if [[ "${target_platform}" == "linux-aarch64" ]]; then
    # Strip absolute dir prefixes in the libc.so linker script
    sysroot_libc_script="${BUILD_PREFIX}/aarch64-conda-linux-gnu/sysroot/usr/lib64/libc.so"
    if [[ ! -f "${sysroot_libc_script}" ]]; then
      sysroot_libc_script="${BUILD_PREFIX}/aarch64-conda-linux-gnu/sysroot/usr/lib/libc.so"
    fi
    perl -i -pe 's#/(?:usr/)?lib(?:64)?/##g' "$sysroot_libc_script"
  elif [[ "${target_platform}" == "linux-"* ]]; then
    sysroot_libc_script="${BUILD_PREFIX}/x86_64-conda-linux-gnu/sysroot/usr/lib64/libc.so"
    perl -i -pe "s|/lib64/libc.so.6|libc.so.6|g" "$sysroot_libc_script"
    perl -i -pe "s|/usr/lib64/libc_nonshared.a|libc_nonshared.a|g" "$sysroot_libc_script"
  fi

  echo "Configuring ..."

  if [[ "${target_platform}" == "linux-"* ]]; then
    bash configure \
      --prefix="${PREFIX}"/ghc-bootstrap \
      --build="${BUILD}" \
      --host="${HOST}" \
      --enable-ghc-toolchain >& "${SRC_DIR}"/_logs/configure.log
  else
    bash configure \
      --prefix="${PREFIX}"/ghc-bootstrap \
      --enable-ghc-toolchain >& "${SRC_DIR}"/_logs/configure.log
  fi

  if [[ -f default.target.ghc-toolchain ]]; then
    cp default.target.ghc-toolchain default.target
  fi
  echo "Running make install with sysroot environment..."
  make install >& "${SRC_DIR}"/_logs/make_install.log

  # Update the installed settings file (find custom libraries, set sysroot, ...)
  update_settings

  if [[ "${target_platform}" == "linux-aarch64" ]]; then
    ghc_installdir="${PREFIX}/ghc-bootstrap"
    privatedir="${ghc_installdir}/lib/ghc-${PKG_VERSION}/lib/private"
    mkdir -p "${privatedir}"

    # Make the deb10 bindist usable against the glibc 2.17 sysroot
    echo "Patching glibc 2.27/2.28 symbol references"
    ${CC} -shared -fPIC -O2 -Wl,-soname,libghc_glibc_compat.so -o "${privatedir}"/libghc_glibc_compat.so "${RECIPE_DIR}"/building/glibc_compat.c

    # Static copy for programs linked by this ghc (full path in the settings file)
    ${CC} -c -fPIC -O2 -o "${SRC_DIR}"/glibc_compat.o "${RECIPE_DIR}"/building/glibc_compat.c
    "${AR:-${HOST}-ar}" rcs "${privatedir}"/libghc_glibc_compat.a "${SRC_DIR}"/glibc_compat.o

    # Static archives: fcntl64 and fcntl share the same ABI on aarch64
    find "${ghc_installdir}" -type f -name 'libHSbase-*.a' | while read -r f; do
      "${OBJCOPY:-${HOST}-objcopy}" --redefine-sym fcntl64=fcntl "$f"
    done

    # Shared objects and executables: drop the symbol version requirement
    find "${ghc_installdir}" -type f | while read -r f; do
      if file "$f" | grep -q ELF; then
        dynsyms=$(readelf --dyn-syms -W "$f" 2>/dev/null || true)
        needs_compat=0
        for sym in fcntl64 statx memfd_create logf powf expf; do
          if grep -Eq "${sym}@GLIBC_2\.(2[0-9]|1[89])" <<< "$dynsyms"; then
            patchelf --clear-symbol-version "${sym}" "$f"
            if [[ "${sym}" != "logf" && "${sym}" != "powf" && "${sym}" != "expf" ]]; then
              needs_compat=1
            fi
          fi
        done
        if [[ "${needs_compat}" == "1" ]]; then
          patchelf --add-needed libghc_glibc_compat.so "$f"
          rel=$(realpath --relative-to="$(dirname "$f")" "${privatedir}")
          current_rpath=$(patchelf --print-rpath "$f")
          patchelf --set-rpath "\$ORIGIN/${rel}${current_rpath:+:$current_rpath}" "$f"
        fi
      fi
    done

    # Verification gate: nothing newer than glibc 2.17 may remain
    glibc_check_failed=0
    while read -r f; do
      if file "$f" | grep -q ELF; then
        if readelf --dyn-syms -W "$f" 2>/dev/null | grep -Eq 'GLIBC_2\.(1[89]|2[0-9]|3[0-9])'; then
          echo "ERROR: $f still references glibc newer than 2.17"
          readelf --dyn-syms -W "$f" 2>/dev/null | grep -E 'GLIBC_2\.(1[89]|2[0-9]|3[0-9])' || true
          glibc_check_failed=1
        fi
      fi
    done < <(find "${ghc_installdir}" -type f)
    while read -r f; do
      if readelf -s -W "$f" 2>/dev/null | grep -q 'UND fcntl64'; then
        echo "ERROR: $f still has an undefined fcntl64 symbol"
        glibc_check_failed=1
      fi
    done < <(find "${ghc_installdir}" -type f -name 'libHSbase-*.a')
    if [[ "${glibc_check_failed}" != "0" ]]; then
      exit 1
    fi
    echo "glibc 2.17 compatibility check passed"

    # Add conda lib RUNPATH for libtinfo consumers
    echo "Adding conda lib RUNPATH for libtinfo consumers"
    find "${ghc_installdir}" -type f | while read -r f; do
      if file "$f" | grep -q ELF; then
        needed=$(patchelf --print-needed "$f" 2>/dev/null || true)
        if grep -q "libtinfo.so" <<< "$needed"; then
          rel=$(realpath --relative-to="$(dirname "$f")" "${PREFIX}/lib")
          current_rpath=$(patchelf --print-rpath "$f")
          patchelf --set-rpath "\$ORIGIN/${rel}${current_rpath:+:$current_rpath}" "$f"
          echo -n "."
        fi
      fi
    done
    echo " done"

    # Verify sysroot compatibility
    echo "Verify sysroot compatibility"
    add_unix_ghci_libraries
    add_prim_bignum_ghci_fixes
    printf 'import System.Posix.Signals\nmain = installHandler sigTERM Default Nothing >> putStrLn "Signal test"\n' > signal_test.hs
    export LD_LIBRARY_PATH="${BUILD_PREFIX}/lib:${LD_LIBRARY_PATH:-}"
    ghc_test_log="${SRC_DIR}"/_logs/ghc_signal_test.log
    "${ghc_installdir}"/bin/ghc -v -L"${BUILD_PREFIX}"/lib signal_test.hs >> "${ghc_test_log}" 2>&1 || {
      cat "${ghc_test_log}"
      exit 1
    }
    if ./signal_test; then
      echo "Signal test passed"
    else
      echo "Signal test failed with exit code $?"
      exit 1
    fi
  elif [[ "${target_platform}" == "linux-"* ]]; then
    # --- Mock PREFIX-installed sysroot for fine-tuning of RPATHs
    mkdir -p "${PREFIX}"/x86_64-conda-linux-gnu/{sysroot,lib}
    cp -r "${BUILD_PREFIX}"/x86_64-conda-linux-gnu/sysroot "${PREFIX}"/x86_64-conda-linux-gnu
    cp -r "${BUILD_PREFIX}"/x86_64-conda-linux-gnu/lib/libgcc_s* "${PREFIX}"/x86_64-conda-linux-gnu/lib

    # Copy ncurses 5 shared libraries to private location
    echo "Bundling ncurses 5 libraries privately"
    mkdir -p "${PREFIX}"/ghc-bootstrap/lib/private
    cp "${BUILD_PREFIX}"/lib/libncurses.so.5* "${PREFIX}"/ghc-bootstrap/lib/private/ 2>/dev/null || true
    cp "${BUILD_PREFIX}"/lib/libtinfo.so.5* "${PREFIX}"/ghc-bootstrap/lib/private/ 2>/dev/null || true
    cp "${BUILD_PREFIX}"/lib/libtinfow.so.5* "${PREFIX}"/ghc-bootstrap/lib/private/ 2>/dev/null || true

    # Fine tune RPATHs
    fine_tune_linux_rpaths
    check_glibc_2_17

    # Verify sysroot compatibility
    echo "Verify sysroot compatibility"
    add_unix_ghci_libraries
    add_prim_bignum_ghci_fixes
    "${PREFIX}"/ghc-bootstrap/bin/ghc-pkg recache
    printf 'import System.Posix.Signals\nmain = installHandler sigTERM Default Nothing >> putStrLn "Signal test"\n' > signal_test.hs
    "${PREFIX}"/ghc-bootstrap/bin/ghc signal_test.hs 2>/dev/null || exit 1
    if [[ -f ./signal_test ]] && ./signal_test; then
      echo "Signal test passed"
    else
      echo "Signal test failed with exit code $?"
      exit 1
    fi

    rm -rf "${PREFIX}"/x86_64-conda-linux-gnu
  fi
  
  # Reduce footprint
  rm -rf "${PREFIX}"/ghc-bootstrap/share/doc/ghc-"${PKG_VERSION}"/html
  find "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}" -name '*_p.a' -delete
  find "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}" -name '*.p_o' -delete
else
  pushd bootstrap-ghc 2>/dev/null || exit 1
    tar cf - ./* | (cd "${PREFIX}/ghc-bootstrap" || exit; tar xf -)
  popd 2>/dev/null || exit 1

  # Update the installed settings file (find custom libraries, set sysroot, ...)
  update_settings

  # Wrap windres
  perl -i -pe 's#("windres command", ")[^"]*"#\1\$topdir/../bin/windres.bat"#g' "${settings_file}"
  cp "${RECIPE_DIR}"/windres.bat "${PREFIX}"/ghc-bootstrap/bin/windres.bat

  # Reduce footprint
  rm -rf "${PREFIX}"/ghc-bootstrap/lib/lib
  rm -rf "${PREFIX}"/ghc-bootstrap/lib/doc/html
  rm -rf "${PREFIX}"/ghc-bootstrap/doc/html
  rm -rf "${PREFIX}"/ghc-bootstrap/mingw

  mkdir -p "${PREFIX}"/ghc-bootstrap/mingw/{include,lib,bin,share}
  echo "Fake mingw directory created at ${PREFIX}/ghc-bootstrap/mingw" | cat >> "${PREFIX}"/ghc-bootstrap/mingw/include/__unused__
  echo "Fake mingw directory created at ${PREFIX}/ghc-bootstrap/mingw" | cat >> "${PREFIX}"/ghc-bootstrap/mingw/lib/__unused__
  echo "Fake mingw directory created at ${PREFIX}/ghc-bootstrap/mingw" | cat >> "${PREFIX}"/ghc-bootstrap/mingw/bin/__unused__
  echo "Fake mingw directory created at ${PREFIX}/ghc-bootstrap/mingw" | cat >> "${PREFIX}"/ghc-bootstrap/mingw/share/__unused__
fi

# Clean up package cache
rm -f "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/lib/package.conf.d/package.cache
rm -f "${PREFIX}"/ghc-bootstrap/lib/ghc-"${PKG_VERSION}"/lib/package.conf.d/package.cache.lock

mkdir -p "${PREFIX}/etc/conda/activate.d"
cp "${RECIPE_DIR}/activate.sh" "${PREFIX}/etc/conda/activate.d/${PKG_NAME}_activate.sh"

# Add package licenses
if [[ "${PKG_VERSION}" != "9.6.7" ]]; then
  mkdir -p "${SRC_DIR}"/license_files
  arch="-${target_platform#*-}"
  arch="${arch//-64/-x86_64}"
  arch="${arch#*-}"
  arch="${arch//arm64/aarch64}"
  os=${target_platform%%-*}
  os="${os//win/windows}"
  if [[ "${target_platform}" == "linux-"* ]] || [[ "${target_platform}" == "osx-"* ]]; then
    share="share"
  else
    share="lib"
  fi
  license_files_dir=$(find "${PREFIX}"/ghc-bootstrap/"${share}"/doc -name "${arch}-${os}-ghc-${PKG_VERSION}*" -type d | head -n 1)

  echo "License files directory: ${license_files_dir}"
  for pkg in $(find "${PREFIX}"/ghc-bootstrap/lib -name '*.conf' -print0 | env -i PATH="$PATH" xargs -0 grep -l '^license:' | sort -u); do
    pkg_name=$(basename "${pkg}" .conf)
    pkg_name=${pkg_name%-*}
    license_file=$(find "${license_files_dir}/${pkg_name}" -name LICENSE | head -n 1)
    if [[ -f "${license_file}" ]]; then
      echo -n "."
      cp "${license_file}" "${SRC_DIR}"/license_files/"${pkg_name}"-LICENSE
    fi
  done
  echo " done"
fi
