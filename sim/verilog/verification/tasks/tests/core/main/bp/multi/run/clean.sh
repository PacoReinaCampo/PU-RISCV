#!/usr/bin/env bash
# The normal entry point accepts make options. Only make clean uses --local.
set -euo pipefail
scope=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
if [[ ${1-} != --local ]]; then
  cd -- "$scope/multi/bin"
  exec make clean "$@"
fi

# Never treat the caller's arbitrary working directory as a simulation tree.
here=$(pwd -P)
engine=${here##*/}
case "$here" in
  "$scope/multi/bin") engines=(ghdl iverilog msim verilator vivado) ;;
  "$scope/multi/bin/msim") engines=(msim) ;;
  "$scope/"ghdl|"$scope/"iverilog|"$scope/"msim|"$scope/"verilator|"$scope/"vivado)
    engines=("$engine") ;;
  *) printf 'Directorio de simulación no reconocido: %s\n' "$here" >&2; exit 2 ;;
esac

shopt -s nullglob
# Remove only regression outputs in shared log locations, never the log root.
clean_regression_logs() {
  local dir=$1
  [[ -d $dir && ! -L $dir ]] || return 0
  local files=("$dir"/rv{32,64}@*.log "$dir"/DCACHE_SIZE*@ICACHE_SIZE*@MEM_LATENCY*@WRITEBUFFER_SIZE*@XLEN{32,64}@*.log)
  if (( ${#files[@]} )); then
    rm -f -- "${files[@]}"
  fi
}

clean_simulator_outputs() (
  [[ -d $1 && ! -L $1 ]] || exit 0
  cd -P -- "$1"
  # Preserve HDL, firmware images, manifests, scripts and simulator settings.
  rm -f -- transcript vsim_stacktrace.vstf work-obj*.cf osvvm-obj*.cf \
    a.out *.vvp *.vcd *.fst *.ghw *.wlf *.wdb *.o *.jou *.pb \
    result.log simulate.log compile.log elaborate.log ghdl.log iverilog.log verilator.log \
    vsim.log vlog.log vcom.log \
    xelab.log xvlog.log xvhdl.log xsim.log vivado.log webtalk.log \
    xsim_*.backup.log vivado_*.backup.log
  # GCC/LLVM GHDL backends can leave an executable named after the top.
  for top in pu_riscv_* peripheral_*; do
    if [[ -f $top && -x $top && ! -L $top && $top != *.* ]] &&
       [[ $(head -c 4 -- "$top") == $'\x7fELF' ]]; then
      rm -f -- "$top"
    fi
  done
  rm -rf -- work xsim.dir .Xil obj_dir
  if [[ ! -L osvvm && -f osvvm/_info ]]; then rm -rf -- osvvm; fi
  clean_regression_logs .
  for dir in log logs; do
    if [[ -d $dir && ! -L $dir ]]; then
      # Legacy drivers use the testbench or the regression case as basename.
      rm -f -- "$dir"/*.log
      rmdir --ignore-fail-on-non-empty -- "$dir"
    fi
  done
)

clean_simulator_outputs "$here"
if [[ $here == "$scope/multi/bin" ]]; then
  clean_simulator_outputs "$scope/multi/run"
  # Older regression drivers compiled in a simulator subdirectory.
  for sim in "${engines[@]}"; do clean_simulator_outputs "$here/$sim"; done
fi

# Default regression logs use the source hierarchy without the tasks/tests layer.
# Leave custom LOG and REGRESSION_LOG_DIR destinations under user control.
relative=${scope##*/sim/}
root=$(realpath -ms -- "${TMPDIR:-/tmp}/pu-riscv")
if [[ $relative != "$scope" && -d $root && ! -L $root ]]; then
  for sim in "${engines[@]}"; do
    dir=$root/${relative/\/tasks\/tests\//\/tasks\/}/$sim
    if [[ -d $dir && -O $dir && $(realpath -e -- "$dir") == "$dir" ]]; then
      clean_regression_logs "$dir"
    fi
  done
fi
