#!/bin/bash

set -ex

# Build with CMake rather than autotools.  HDF4's autotools build refuses to
# build the Fortran interface and shared libraries at the same time
# (configure.ac: "Cannot build shared fortran libraries"), so the previous
# --enable-shared build had to pass --disable-fortran.  The CMake build has no
# such restriction, so we get shared C libraries AND the Fortran interface in a
# single build.  See conda-forge/hdf4-feedstock#39.

# HDF4 4.2.15's Fortran stubs pass mismatched argument types (e.g. CHARACTER(*)
# vs INTEGER(4)) to the same routine, which gfortran >= 10 rejects by default.
# conda-forge ships a modern gfortran, so allow the legacy mismatch.  See
# conda-forge/hdf4-feedstock#39.
export FFLAGS="${FFLAGS:-} -fallow-argument-mismatch"
export FCFLAGS="${FCFLAGS:-} -fallow-argument-mismatch"

# The ncgen/ncdump/hdiff tools are K&R-era C (undeclared yyerror/getopt/write,
# implicit int), which GCC 14+ and clang 16+ reject; the libraries are clean.
export CFLAGS="${CFLAGS:-} -Wno-error=implicit-function-declaration -Wno-error=implicit-int"

mkdir build
cd build

# try_run() cannot execute target binaries when cross-compiling (osx-arm64 is
# built on osx-64); preset the printf-width probe, whose result is unused.
if [[ "${CONDA_BUILD_CROSS_COMPILATION:-}" == "1" ]]; then
    CMAKE_ARGS="${CMAKE_ARGS} -D H4_PRINTF_LL_TEST_RUN=0 -D H4_PRINTF_LL_TEST_RUN__TRYRUN_OUTPUT=PRINTF_LL_WIDTH=[ll]"
fi

# HDF4_ENABLE_NETCDF=OFF keeps HDF4's bundled netCDF-2 API out of the package so
# it cannot clash with the real netcdf-c (same reason the autotools build passed
# --disable-netcdf).  With it off the mfhdf header installs as hdf4_netcdf.h.
cmake ${CMAKE_ARGS} \
    -G Ninja \
    -D CMAKE_BUILD_TYPE=Release \
    -D CMAKE_INSTALL_PREFIX="${PREFIX}" \
    -D CMAKE_INSTALL_LIBDIR=lib \
    -D CMAKE_PREFIX_PATH="${PREFIX}" \
    -D BUILD_SHARED_LIBS=ON \
    -D BUILD_STATIC_LIBS=ON \
    -D HDF4_BUILD_FORTRAN=ON \
    -D HDF4_BUILD_JAVA=OFF \
    -D HDF4_ENABLE_NETCDF=OFF \
    -D HDF4_BUILD_XDR_LIB=OFF \
    -D HDF4_BUILD_HL_LIB=ON \
    -D HDF4_BUILD_TOOLS=ON \
    -D HDF4_BUILD_UTILS=ON \
    -D HDF4_BUILD_EXAMPLES=OFF \
    -D HDF4_ENABLE_Z_LIB_SUPPORT=ON \
    -D HDF4_ENABLE_JPEG_LIB_SUPPORT=ON \
    -D HDF4_ENABLE_SZIP_SUPPORT=OFF \
    -D BUILD_TESTING=OFF \
    ..

# HDF4 has no C++ sources; fail if any project() enabled CXX anyway.
if ls CMakeFiles/*/CMakeCXXCompiler.cmake >/dev/null 2>&1; then echo "CXX language enabled" >&2; exit 1; fi

cmake --build . -j "${CPU_COUNT}"
cmake --install .

# The autotools build also shipped free-form .f90 copies of the Fortran include
# files (hdf.f90, dffunc.f90, mffunc.f90), generated from the fixed-form .inc;
# the CMake build installs only the .inc.  Free-form consumers include e.g.
# "hdf.f90", so regenerate them with HDF4's own conversion (hdf/src/Makefile.am:
# .inc.f90 rule): turn fixed-form C-comments and column-6 continuations into
# free-form.
pushd "${PREFIX}/include"
for base in hdf dffunc mffunc; do
    if [[ -f "${base}.inc" && ! -f "${base}.f90" ]]; then
        sed -e 's/^[cC]/!/' -e 's/^     [^ ]/     \&/' "${base}.inc" > "${base}.f90"
    fi
done
popd

# Avoid clashing binary names with the netcdf package (the autotools recipe did
# the same rename).  Only present if the tools were built.
for tool in ncdump ncgen ncdump-shared ncgen-shared; do
    if [[ -f "${PREFIX}/bin/${tool}" ]]; then
        mv "${PREFIX}/bin/${tool}" "${PREFIX}/bin/h4_${tool}"
    fi
done

# Do not ship files the autotools build did not: netcdf.inc (netCDF-2 Fortran
# include) clobbers netcdf-fortran's, error.h shadows glibc's <error.h>, and
# alloc.h/glist.h are internal and unused by any installed header.  The
# pkg-config file is new and malformed (-l/abs/path/libjpeg).
rm -f "${PREFIX}"/include/{netcdf.inc,error.h,alloc.h,glist.h}
rm -f "${PREFIX}"/lib/pkgconfig/{df,hdf}-*.pc
rm -f "${PREFIX}"/share/{COPYING,RELEASE.txt,USING_HDF4_CMake.txt}

# macOS uses HDF4's bundled XDR, whose headers have generic names; prefix them
# like hdf4_netcdf.h so they cannot clash with another package's.
if [[ -e "${PREFIX}/include/xdr.h" ]]; then
    mv "${PREFIX}/include/types.h" "${PREFIX}/include/hdf4_types.h"
    mv "${PREFIX}/include/xdr.h" "${PREFIX}/include/hdf4_xdr.h"
    sed -i.bak -E -e 's|^(#include[[:space:]]+)"types.h"|\1"hdf4_types.h"|' \
        -e 's|^(#include[[:space:]]+)"xdr.h"|\1"hdf4_xdr.h"|' "${PREFIX}/include/local_nc.h"
    rm -f "${PREFIX}/include/local_nc.h.bak"
fi

# CMake installs a stub h4cc that calls the build-env compiler and the deleted
# .pc file; install the autotools h4cc instead, configured as autotools would.
# libz.so/libz.dylib come only with the zlib dev package; hdf4 depends on libzlib,
# so h4cc and the CMake targets link its versioned file instead.
if [[ "${target_platform}" == osx-* ]]; then zlib_rt=libz.1.dylib; else zlib_rt=libz.so.1; fi
sed -i.bak "s|${PREFIX}/lib/libz${SHLIB_EXT}\([;\"]\)|${PREFIX}/lib/${zlib_rt}\1|g" "${PREFIX}/share/cmake/hdf4/hdf4-targets.cmake"
rm -f "${PREFIX}/share/cmake/hdf4/hdf4-targets.cmake.bak"
h4_libs="-ljpeg \${libdir}/${zlib_rt}"
if [[ -e "${PREFIX}/lib/libhdf4_xdr${SHLIB_EXT}" ]]; then
    h4_libs="-lhdf4_xdr ${h4_libs}"  # macOS: libmfhdf uses the bundled XDR
fi
sed -e "s|@prefix@|${PREFIX}|" -e 's|@exec_prefix@|${prefix}|' \
    -e 's|@libdir@|${exec_prefix}/lib|' -e 's|@includedir@|${prefix}/include|' \
    -e "s|@host_os@|${HOST#*-*-}|" -e "s|@CC@|$(basename "${CC}")|" \
    -e 's|@CFLAGS@|-O2|' -e 's|@CPPFLAGS@||' \
    -e "s|@LDFLAGS@|-Wl,-rpath,${PREFIX}/lib|" -e "s|@LIBS@|${h4_libs}|" \
    -e 's|@enable_static@|yes|' \
    "${SRC_DIR}/hdf/util/h4cc.in" > "${PREFIX}/bin/h4cc"
chmod 755 "${PREFIX}/bin/h4cc"

# The build summary names build-env tools; keep their names, drop the paths.
sed -i.bak -e "s| -isystem ${BUILD_PREFIX}/include||g" -e "s| -I${BUILD_PREFIX}/include||g" \
    -e "s|${BUILD_PREFIX}/bin/||g" -e "s|${BUILD_PREFIX}|\$BUILD_PREFIX|g" "${PREFIX}/lib/libhdf4.settings"
rm -f "${PREFIX}/lib/libhdf4.settings.bak"

# Strip docs/man/examples we do not ship.
rm -rf "${PREFIX}/share/man" "${PREFIX}/share/hdf4_examples" "${PREFIX}/examples" || true
