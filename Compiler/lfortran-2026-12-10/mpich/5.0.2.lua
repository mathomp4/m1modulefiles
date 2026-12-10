--[[

Experimental MPICH build with LFortran 2026-12-10 on macOS arm64.
Goal: build applications that use both preprocessed .F90 sources and `use mpi`.

wget https://www.mpich.org/static/downloads/5.0.2/mpich-5.0.2.tar.gz
tar -xf mpich-5.0.2.tar.gz
cd mpich-5.0.2

ml lfortran/2026-12-10

mkdir build-lfortran-2026-12-10 && cd build-lfortran-2026-12-10

../configure \
  CC=clang CXX=clang++ FC=lfortran \
  FCFLAGS='--cpp-infer --separate-compilation --implicit-typing --implicit-interface --implicit-argument-casting' \
  MPICH_MPIFORT_FCFLAGS='--cpp-infer' \
  MPICH_MPIF77_FFLAGS='--cpp-infer' \
  --with-device=ch3:nemesis \
  --without-hwloc \
  --prefix=$HOME/installed/Compiler/lfortran-2026-12-10/mpich/5.0.2 |& tee configure.lfortran-2026-12-10.log

mv config.log config.lfortran-2026-12-10.log
make -j6 |& tee make.lfortran-2026-12-10.log
make check |& tee makecheck.lfortran-2026-12-10.log
make install |& tee makeinstall.lfortran-2026-12-10.log

Build notes — why each flag/option is here (and what can be revisited later):

* `ml lfortran/2026-12-10` (prerequisite environment):
  Besides putting `lfortran` on PATH, the compiler module sets
  `LFORTRAN_LINKER=clang`. LFortran's default built-in `ld64.lld` fails on
  MacOSX27.2.sdk `.tbd` files (`unknown architecture arm64e.x1-macos`), so
  `LFORTRAN_LINKER=clang` is required both during MPICH configure/build and
  whenever running `mpifort`.

* `FCFLAGS` vs `MPICH_MPIFORT_FCFLAGS` / `MPICH_MPIF77_FFLAGS`:
  MPICH does NOT copy `FCFLAGS` into the installed `mpifort`/`mpif77` wrapper
  scripts (`final_fcflags` in `mpifort.bash.in` comes only from
  `MPICH_MPIFORT_FCFLAGS` and `WRAPPER_FCFLAGS`). Flags needed only while
  building MPICH itself go in `FCFLAGS`; flags that `mpifort` must pass to
  every user invocation go in `MPICH_MPIFORT_FCFLAGS` (and `MPICH_MPIF77_FFLAGS`
  for `mpif77`).

* `--cpp-infer` (in `FCFLAGS`, `MPICH_MPIFORT_FCFLAGS`, `MPICH_MPIF77_FFLAGS`):
  LFortran does not preprocess `.F`/`.F90` files by default (it warns
  `#define ignored; help: use '--cpp'`). Without `--cpp-infer` in `FCFLAGS`,
  configure's `.F90` probe fails, its `$CPP -C -P` fallback also fails under
  Apple clang (`invalid value 'f95' in '-x f95'`), and MPICH writes
  `FCCPP="false"` into `mpifort` — causing `mpifort` to reject all `.F`/`.F90`
  files. Putting `--cpp-infer` in `FCFLAGS` makes configure set `FCCPP=""`,
  and putting it in `MPICH_MPIFORT_FCFLAGS`/`MPICH_MPIF77_FFLAGS` makes
  `mpifort` preprocess `.F`/`.F90` while leaving lowercase `.f`/`.f90`
  untouched (matching gfortran/ifx/flang, unlike `--cpp` which forces
  preprocessing even on `.f90`).

* `--separate-compilation` (in `FCFLAGS` only):
  By default, `lfortran -c` uses whole-program `.mod` compilation: it writes
  ASR into `.mod` and emits empty `.o` files (0 defined `T` symbols) for
  modules, expecting the final program unit to codegen them. Most of MPICH's
  `use mpi` (`mpi_base.f90`, `pmpi_base.f90`) is just interface blocks to C
  wrappers in `libmpifort.a`, but `mpi_sizeofs.f90` defines real Fortran
  module subroutines (`MPI_SIZEOF_*`) and `mpi_constants.f90` defines the
  `MPIPRIV*` common blocks (and `mpi_f08`, once supported, is all module
  procedures). Putting `--separate-compilation` in `FCFLAGS` makes LFortran
  emit real machine code into `libmpifort.a` so downstream builds compiled
  with `--separate-compilation` (e.g. GFE / gFTL-shared / fArgParse / pFUnit)
  link cleanly — while still linking cleanly with default whole-program
  callers (verified: no duplicate-symbol errors). Kept OUT of
  `MPICH_MPIFORT_FCFLAGS` so `mpifort` doesn't break if linking against a
  third-party LFortran library built without `--separate-compilation`;
  projects that want it opt in via their own flags (e.g. `cmake/LFortran.cmake`).

* `--implicit-typing --implicit-interface --implicit-argument-casting` (in `FCFLAGS`):
  LFortran enforces strict modern Fortran by default (no implicit typing,
  no implicit interfaces, no implicit argument casting). MPICH's legacy F77
  configure probes and Fortran 77/90 binding code rely on those legacy
  semantics during configure and build. Kept out of `MPICH_MPIFORT_FCFLAGS` so
  user code still gets LFortran's strict checking by default — EXCEPT note
  that for `use mpi` programs calling choice-buffer routines (e.g. `mpi_bcast`,
  `mpi_send`, `mpi_allreduce`), MPICH's `mpi.mod` intentionally omits explicit
  interfaces, so those programs need `--implicit-interface` at compile time
  (or add `--implicit-interface` to `MPICH_MPIFORT_FCFLAGS` if you want
  `mpifort` to accept them automatically).

* Why `--mangle-underscore-external` is intentionally OMITTED:
  LFortran's default ABI uses lowercase names with NO trailing underscore
  (`_mpi_init`). Earlier builds passed `--mangle-underscore-external` in
  `FCFLAGS`, which caused configure to detect `F77_NAME_LOWER_USCORE` and
  export `_mpi_init_` from `libmpifort.a` — breaking bare `mpifort` (which
  emitted `_mpi_init`) and risking ABI mismatches with non-MPI LFortran
  libraries. Omitting it lets MPICH detect `F77_NAME_LOWER` (natively
  supported in `src/binding/fortran/mpif_h/fortran_profile.h`), matching
  LFortran's default ABI everywhere. (The older `_mpi_init~genericprocedure_`
  bug, https://github.com/lfortran/lfortran/issues/16167, is fixed in
  2026-12-10.)

* `--with-device=ch3:nemesis`:
  Uses MPICH's simpler CH3 shared-memory + TCP device instead of CH4/OFI
  (libfabric), avoiding macOS libfabric quirks on a laptop (see commented
  `FI_PROVIDER` note at bottom).

* `--without-hwloc`:
  Bundled hwloc's configure injects raw macOS `-framework Foundation` /
  `-framework IOKit` flags into linker lines, which LFortran currently rejects
  as unknown options. Skipping hwloc disables NUMA/topology-aware process
  binding, which doesn't really matter on a single-socket Apple Silicon
  laptop. Can be dropped if/when LFortran accepts `-framework` flags (or
  passes them through to the linker).

* Bindings & testing status:
  Configure enables `mpif.h` and `use mpi`, but not `use mpi_f08`.
  `make check` only exercises a subset of tests (~52) and does not validate
  the Fortran MPI bindings — run a real `.F90` `use mpi` smoke test (including
  a choice-buffer call like `mpi_bcast` and `mpi_sizeof`) after `make install`.
  Do not pass `--disable-f90`; it disables the `use mpi` binding.

--]]

family("MPI")
prereq("lfortran/2026-12-10")

local compilername = "lfortran-2026-12-10"

local version = "5.0.2"
local compiler = pathJoin("Compiler",compilername)
local homedir = os.getenv("HOME")
local installdir = pathJoin(homedir,"installed")
local pkgdir = pathJoin(installdir,compiler,"mpich",version)

-- Setup Modulepath for packages built by this MPI stack
local mroot = os.getenv("MODULEPATH_ROOT")
local mdir = pathJoin(mroot,"MPI/lfortran-2026-12-10",("mpich-"..version))
prepend_path("MODULEPATH", mdir)

setenv("MPICH",pkgdir)
setenv("MPIHOME",pkgdir)
setenv("MPI_HOME",pkgdir)

prepend_path("PATH",pathJoin(pkgdir,"bin"))
prepend_path("LD_LIBRARY_PATH",pathJoin(pkgdir,"lib"))
prepend_path("DYLD_LIBRARY_PATH",pathJoin(pkgdir,"lib"))
prepend_path("LIBRARY_PATH",pathJoin(pkgdir,"lib"))
prepend_path("INCLUDE",pathJoin(pkgdir,"include"))
prepend_path("MANPATH",pathJoin(pkgdir,"share/man"))

-- Use libfabric's sockets provider at runtime.  The tcp provider can abort
-- during MPI_Finalize on macOS (fabricclose reports the selected NIC busy).
-- setenv("FI_PROVIDER","sockets")
