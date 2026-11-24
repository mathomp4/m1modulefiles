--[[

Experimental MPICH build with LFortran 0.69.0 on macOS arm64.
Goal: build applications that use both preprocessed .F90 sources and `use mpi`.
The build below passed `make check`, but `use mpi` still fails to link.

wget https://www.mpich.org/static/downloads/5.0.2/mpich-5.0.2.tar.gz
tar -xf mpich-5.0.2.tar.gz
cd mpich-5.0.2

ml lfortran/0.69.0

mkdir build-lfortran-0.69.0-retry && cd build-lfortran-0.69.0-retry
set -o pipefail

../configure \
  CC=clang CXX=clang++ FC=lfortran \
  FCFLAGS='--implicit-typing --implicit-interface --implicit-argument-casting --mangle-underscore-external' \
  --with-device=ch3:nemesis \
  --without-hwloc \
  --prefix=$HOME/installed/Compiler/lfortran-0.69.0/mpich/5.0.2 |& tee configure.lfortran-0.69.0.log

mv config.log config.lfortran-0.69.0.log
make -j6 |& tee make.lfortran-0.69.0.log
make check |& tee makecheck.lfortran-0.69.0.log
make install |& tee makeinstall.lfortran-0.69.0.log

Build notes:
* The original configure failed because bundled hwloc added raw macOS
  -framework flags that LFortran rejects. --without-hwloc avoids those flags.
* Configure enabled `mpif.h` and `use mpi`, but not `use mpi_f08`.
  `make check` passed 52 tests; it did not validate the Fortran MPI bindings.
* This build's mpifort rejects .F and .F90 because configure probed without
  preprocessing enabled. For the next build, try FC='lfortran --cpp' with the
  same FCFLAGS. The probes and an uppercase .F90 two-rank `mpif.h` smoke test
  passed with --cpp, but the full rebuild has not been tested.
* `use mpi` remains blocked: libmpifort exports _mpi_init_, but LFortran emits
  _mpi_init by default or _mpi_init~genericprocedure_ with
  --mangle-underscore-external. Track https://github.com/lfortran/lfortran/issues/16167
  and rerun the `use mpi` .F90 smoke test when this is fixed. Do not use
  --disable-f90 for that build; it disables the required `use mpi` binding.

--]]

family("MPI")
prereq("lfortran/0.69.0")

local compilername = "lfortran-0.69.0"

local version = "5.0.2"
local compiler = pathJoin("Compiler",compilername)
local homedir = os.getenv("HOME")
local installdir = pathJoin(homedir,"installed")
local pkgdir = pathJoin(installdir,compiler,"mpich",version)

-- Setup Modulepath for packages built by this MPI stack
local mroot = os.getenv("MODULEPATH_ROOT")
local mdir = pathJoin(mroot,"MPI/lfortran-0.69.0",("mpich-"..version))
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
