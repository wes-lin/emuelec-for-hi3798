# CMake toolchain file for the Hi3798MV200 standalone Lightspark (Flash) build.
# Target: AArch64 LP64, glibc 2.22, vendor GCC 5.1.1 toolchain, Mali-450 GLES2.
#
# Values come from environment variables, not -D cache variables: CMake re-reads
# the toolchain file inside try_compile() sub-projects, and those do not inherit
# the parent's cache.  Env vars are the only channel that survives that trip.

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)

if(NOT DEFINED ENV{HISTB_TOOLCHAIN_ROOT})
  message(FATAL_ERROR "HISTB_TOOLCHAIN_ROOT must be exported before configuring")
endif()
set(_hstb_tc "$ENV{HISTB_TOOLCHAIN_ROOT}")
set(_hstb_sysroot "$ENV{HISTB_SYSROOT}")
set(_hstb_vendor_inc "$ENV{HISTB_VENDOR_INCLUDE}")
set(_hstb_vendor_lib "$ENV{HISTB_VENDOR_LIB}")

set(CROSS_PREFIX "${_hstb_tc}/bin/aarch64-histbv100-linux-")

set(CMAKE_C_COMPILER   "${CROSS_PREFIX}gcc")
set(CMAKE_CXX_COMPILER "${CROSS_PREFIX}g++")
set(CMAKE_AR           "${CROSS_PREFIX}ar"      CACHE FILEPATH "")
set(CMAKE_RANLIB       "${CROSS_PREFIX}ranlib"  CACHE FILEPATH "")
set(CMAKE_STRIP        "${CROSS_PREFIX}strip"   CACHE FILEPATH "")
set(CMAKE_NM           "${CROSS_PREFIX}nm"      CACHE FILEPATH "")
set(CMAKE_OBJCOPY      "${CROSS_PREFIX}objcopy" CACHE FILEPATH "")

set(CMAKE_FIND_ROOT_PATH "${_hstb_sysroot}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)

# The vendor tree is not a sysroot, so point the module-mode finders at it
# explicitly.  Lightspark uses FindZLIB/FindJPEG/FindPNG/FindFreetype, and the
# SDK ships those as shared objects below lib64/share with headers in include/.
set(CMAKE_INCLUDE_PATH "${_hstb_vendor_inc}")
set(CMAKE_LIBRARY_PATH "${_hstb_vendor_lib}")

# -march=armv8-a matches port/env.sh HISTB_ARCH_FLAGS for mv200.
set(CMAKE_C_FLAGS_INIT   "--sysroot=${_hstb_sysroot} -march=armv8-a")
set(CMAKE_CXX_FLAGS_INIT "--sysroot=${_hstb_sysroot} -march=armv8-a")
set(CMAKE_EXE_LINKER_FLAGS_INIT    "--sysroot=${_hstb_sysroot}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "--sysroot=${_hstb_sysroot}")

include_directories(SYSTEM "${_hstb_vendor_inc}")
