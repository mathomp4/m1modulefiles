--[[ lmod for clang + lfortran built from source using pixi

Prerequisite:

brew install pixi

Initial checkout:

cd ~/Lfortran
git clone https://github.com/lfortran/lfortran.git

Build and install lfortran:

cd ~/Lfortran/lfortran
git pull --ff-only

VERSION=$(date +%Y-%m-%d)
INSTALL_PREFIX="$HOME/installed/Core/lfortran/$VERSION"

pixi run -e llvm21 build \
   -DCMAKE_BUILD_TYPE=Release \
   -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX"

pixi run -e llvm21 cmake --install build/llvm21

git rev-parse HEAD > "$INSTALL_PREFIX/git-commit.txt"

"$INSTALL_PREFIX/bin/lfortran" --version

unset VERSION INSTALL_PREFIX

Note: Retain the source checkout and its .pixi directory,
as the installed compiler may depend on libraries therein.

--]]

family("Compiler")

local cbindir = pathJoin("/usr/bin")

local version = myModuleVersion()
local compiler = "lfortran"
local homedir = os.getenv("HOME")
local installdir = pathJoin(homedir,"installed/Core",compiler,version)
local fbindir = pathJoin(installdir,"bin")

-- Setup Modulepath for packages built by this compiler
local mroot = os.getenv("MODULEPATH_ROOT")
local mdir  = pathJoin(mroot,"Compiler",compiler .. "-" .. version)
prepend_path("MODULEPATH", mdir)

prepend_path("PATH",fbindir)

setenv("CC",pathJoin(cbindir,"clang"))
setenv("CXX",pathJoin(cbindir,"clang++"))
setenv("FC",pathJoin(fbindir,"lfortran"))
setenv("F90",pathJoin(fbindir,"lfortran"))

-- Use Apple's clang/ld instead of lfortran's built-in ld64.lld, which fails on arm64e.x1-macos in MacOSX27.2.sdk .tbd files
setenv("LFORTRAN_LINKER","clang")

-- lfortran -g invokes llvm-dwarfdump at link time; append Xcode's toolchain bin so llvm-dwarfdump is found without shadowing /usr/bin/clang
append_path("PATH", "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin")

-- per scivision, set OpenMP_ROOT for clang: https://gist.github.com/scivision/16c2ca1dc250f54d34f1a1a35596f4a0
local homebrewdir = os.getenv("BREWPATH")
setenv("OpenMP_ROOT",pathJoin(homebrewdir,"opt/libomp"))
