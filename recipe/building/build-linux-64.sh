#!/usr/bin/env bash
set -eu

unset build_alias
unset host_alias

# Create directories for binaries and logs
_topdir="${GHC_INSTALLDIR}/lib/ghc-${PKG_VERSION}"
settings_topdir="\\\$topdir/../../.."

_privatedir="${_topdir}/private"
settings_private="\\\$topdir/private"

mkdir -p "${_privatedir}"

# Correct sysroot redirection to system libc
sysroot_libc_script="${BUILD_PREFIX}/x86_64-conda-linux-gnu/sysroot/usr/lib64/libc.so"
perl -i -pe "s|/lib64/libc.so.6|libc.so.6|g" "$sysroot_libc_script"
perl -i -pe "s|/usr/lib64/libc_nonshared.a|libc_nonshared.a|g" "$sysroot_libc_script"
perl -i -pe "s|/lib64/ld-linux-x86-64.so.2|ld-2.17.so|g" "$sysroot_libc_script"

# This is needed by make install to use ncurses 5
export LD_PRELOAD=${BUILD_PREFIX}/lib/libtinfo.so
./configure --prefix="${GHC_INSTALLDIR}" >& "${SRC_DIR}"/_logs/configure.log

echo "Running make install ..."
make install >& "${SRC_DIR}"/_logs/make_install.log

settings_file=$(find "${_topdir}" -name settings)
perl -i -pe 's#($ENV{BUILD_PREFIX}|$ENV{PREFIX})/bin/##g' "${settings_file}"

# Add system libs
perl -i -pe "s#(C compiler link flags\", \")([^\"]*)\"#\1\2 -Wl,-L${settings_private} -Wl,-rpath ${settings_private} -Wl,-L${settings_topdir}/lib -Wl,-rpath,${settings_topdir}/lib -Wl,-rpath-link,${settings_topdir}/lib\"#g" "${settings_file}"
perl -i -pe "s#(ld flags\", \")([^\"]*)\"#\1\2 -L${settings_private} -rpath ${settings_private} -L"${settings_topdir}"/lib -rpath ${settings_topdir}/lib -rpath-link ${settings_topdir}/lib\"#g" "${settings_file}"

# Add sysroot
perl -i -pe "s#(C compiler flags\", \")([^\"]*)\"#\1\2 -I${settings_topdir}/x86_64-conda-linux-gnu/sysroot/usr/include\"#g" "${settings_file}"
perl -i -pe "s#(C\+\+ compiler flags\", \")([^\"]*)\"#\1\2 -I${settings_topdir}/x86_64-conda-linux-gnu/sysroot/usr/include\"#g" "${settings_file}"
# No sysroot lib dirs as -L in the link flags: ghc's in-process linker (Template
# Haskell) would dlopen the 2.17 sysroot libs into a process on the host glibc.

# # Add FLAGS
# perl -i -pe "s#(C compiler flags\", \")([^\"]*)\"#\1\2 ${CFLAGS}\"#g" "${settings_file}"
# perl -i -pe "s#(C\+\+ compiler flags\", \")([^\"]*)\"#\1\2 ${CXXFLAGS}\"#g" "${settings_file}"
# perl -i -pe "s#(ld flags\", \")([^\"]*)\"#\1\2 ${LDFLAGS}\"#g" "${settings_file}"

# Remove no-pie
perl -i -pe "s#(compiler supports -no-pie\", \")[^\"]*\"#\1YES\"#g" "${settings_file}"

echo "Bundling ncurses 5 libraries privately"
# Copy ncurses 5 shared libraries to private location
cp "${BUILD_PREFIX}"/lib/lib{ncurses,tinfo,tinfow}.so.5* "${_topdir}"/private/ 2>/dev/null

# Update rpath for GHC binaries to use private libraries first
find "${_topdir}"/bin -name "ghc*" -type f -executable | while read -r binary; do
  if file "$binary" | grep -q "ELF"; then
    if ldd "$binary" 2>/dev/null | grep -q "libncurses\|libtinfo"; then
      current_rpath=$(patchelf --print-rpath "$binary" 2>/dev/null || echo "")
      private_lib="\$ORIGIN/../private"

      new_rpath="${private_lib}${current_rpath:+:$current_rpath}"
      patchelf --set-rpath "$new_rpath" "$binary" 2>/dev/null && echo -n "."
    fi
  fi
done
echo " done"

# Verification gate: the centos7 bindist runs against the host glibc, so nothing
# newer than glibc 2.17 may be needed (the __glibc >= 2.17 contract)
glibc_check_failed=0
while read -r f; do
  if file "$f" | grep -q ELF; then
    if readelf --dyn-syms -W "$f" 2>/dev/null | grep -Eq 'GLIBC_2\.(1[89]|2[0-9]|3[0-9])'; then
      echo "ERROR: $f still references glibc newer than 2.17"
      glibc_check_failed=1
    fi
  fi
done < <(find "${GHC_INSTALLDIR}" -type f)
if [[ "${glibc_check_failed}" != "0" ]]; then
  exit 1
fi
echo "glibc 2.17 compatibility check passed"

# The ghc loader would dlopen the glibc 2.17 sysroot librt/libdl named by unix's
# extra-libraries; extra-ghci-libraries replaces extra-libraries for the interpreter only.
pkgdb="${_topdir}/package.conf.d"
unix_confs=0
for f in "${pkgdb}"/unix-*.conf "${pkgdb}"/unix-*.conf.copy; do
  [[ -f "${f}" ]] || continue
  [[ "${f}" == *.conf ]] && unix_confs=$((unix_confs + 1))
  echo "${f}: $(grep '^extra-libraries:' "${f}" || echo 'no extra-libraries line')"
  if grep -E '^extra-libraries:' "${f}" | grep -Eq '[[:space:]:](rt|dl)([[:space:]]|$)'; then
    if ! grep -q '^extra-libraries:.*[[:space:]]util\([[:space:]]\|$\)' "${f}"; then
      echo "ERROR: ${f} lists rt/dl but not util in extra-libraries"
      exit 1
    fi
    if ! grep -q '^extra-ghci-libraries:' "${f}"; then
      perl -i -pe 's/^(extra-libraries:.*)$/$1\nextra-ghci-libraries: util/' "${f}"
    fi
  fi
done
if [[ "${unix_confs}" == "0" ]]; then
  echo "ERROR: no unix-*.conf found in ${pkgdb}"
  exit 1
fi

# ghc-prim's extra-libraries c/m send the loader to the sysroot libc.so script;
# extra-ghci-libraries: util keeps it off.
ghc_prim_confs=0
for f in "${pkgdb}"/ghc-prim-*.conf "${pkgdb}"/ghc-prim-*.conf.copy; do
  [[ -f "${f}" ]] || continue
  [[ "${f}" == *.conf ]] && ghc_prim_confs=$((ghc_prim_confs + 1))
  echo "${f}: $(grep '^extra-libraries:' "${f}" || echo 'no extra-libraries line')"
  if grep -E '^extra-libraries:' "${f}" | grep -Eq '[[:space:]:](c|m)([[:space:]]|$)'; then
    if ! grep -q '^extra-ghci-libraries:' "${f}"; then
      perl -i -pe 's/^(extra-libraries:.*)$/$1\nextra-ghci-libraries: util/' "${f}"
    fi
  fi
done
if [[ "${ghc_prim_confs}" == "0" ]]; then
  echo "ERROR: no ghc-prim-*.conf found in ${pkgdb}"
  exit 1
fi

# ghc-bignum's extra-libraries gmp: the loader only searches the package's own dirs,
# so add the conda lib dir to dynamic-library-dirs (relocatable via ${pkgroot}).
bignum_confs=0
for f in "${pkgdb}"/ghc-bignum-*.conf "${pkgdb}"/ghc-bignum-*.conf.copy; do
  [[ -f "${f}" ]] || continue
  [[ "${f}" == *.conf ]] && bignum_confs=$((bignum_confs + 1))
  echo "${f}: $(grep '^extra-libraries:' "${f}" || echo 'no extra-libraries line')"
  echo "${f}: $(grep -A2 '^dynamic-library-dirs:' "${f}" || echo 'no dynamic-library-dirs line')"
  if ! grep -q '^dynamic-library-dirs:' "${f}"; then
    echo "ERROR: ${f} has no dynamic-library-dirs line"
    exit 1
  fi
  if ! grep -q '[$]{pkgroot}/[.][.]/[.][.]/[.][.]/lib' "${f}"; then
    perl -i -pe 's|^(dynamic-library-dirs:.*)$|$1 \${pkgroot}/../../../lib|' "${f}"
  fi
done
if [[ "${bignum_confs}" == "0" ]]; then
  echo "ERROR: no ghc-bignum-*.conf found in ${pkgdb}"
  exit 1
fi

# Verify sysroot compatibility
echo "Verify sysroot compatibility"
printf 'import System.Posix.Signals\nmain = installHandler sigTERM Default Nothing >> putStrLn "Signal test"\n' > signal_test.hs

ghc_test_log="${SRC_DIR}"/_logs/ghc_signal_test.log

# Add BUILD_PREFIX/lib to LD_LIBRARY_PATH for build-time test
# This helps the linker find libgmp during the build-time verification
export LD_LIBRARY_PATH="${BUILD_PREFIX}/lib:${LD_LIBRARY_PATH:-}"

"${GHC_INSTALLDIR}"/bin/ghc -v -L"${BUILD_PREFIX}"/lib signal_test.hs >> "${ghc_test_log}" 2>&1 || {
  cat "${ghc_test_log}"
  exit 1
}

if ./signal_test; then
  echo "Signal test passed"
else
  echo "Signal test failed with exit code $?"
  exit 1
fi

cp "${RECIPE_DIR}/activate.sh" "${PREFIX}/etc/conda/activate.d/${PKG_NAME}_activate.sh"
