#!/bin/bash

PROGRAM=$1
if [ -z "$PROGRAM" ]; then
    echo "PROGRAM is missing";
    echo "Usage: ./p4_build.sh PROGRAM";
    exit 1
fi

# Check parameters
if [ -z "${SDE+x}" ]; then
    echo "SDE is unset";
    echo "set: SDE=~/bf-sde-x.y.z/";
    exit 1
else
    echo "SDE is set to '$SDE'";
fi

if [ -z "${SDE_INSTALL+x}" ]; then
    echo "SDE_INSTALL is unset";
    echo "set: SDE_INSTALL=\$SDE/install";
    exit 1
else
    echo "SDE_INSTALL is set to '$SDE_INSTALL'";
fi

if [ -z "${PROJECT_SRC+x}" ]; then
    echo "PROJECT_SRC is unset";
    echo "set: PROJECT_SRC=/home/dev/project";
    exit 1
fi

ARCH=tofino

cd "$SDE_INSTALL/bin" || exit 1

# Compile P4 code into binaries
./p4c "$PROJECT_SRC/src/$PROGRAM/$PROGRAM.p4" -b "$ARCH" -o "$SDE_INSTALL/share/p4/targets/$ARCH/$PROGRAM" --std p4-16 --Wdisable
p4c_status=$?
if [ $p4c_status -ne 0 ]; then
    echo "Falha ao compilar."
    exit $p4c_status
fi

# Generate conf files to simulator
./p4c-gen-bfrt-conf --name "$PROGRAM" --device "$ARCH" --pipe pipe --testdir "$SDE_INSTALL/share/p4/targets/$ARCH/$PROGRAM" --installdir "$SDE_INSTALL/share/p4/targets/$ARCH/$PROGRAM"
conf_status=$?
if [ $conf_status -ne 0 ]; then
    echo "Falha ao gerar configuracao BFRT."
    exit $conf_status
fi

mv "$SDE_INSTALL/share/p4/targets/$ARCH/$PROGRAM/bfrt.json" "$SDE_INSTALL/share/p4/targets/$ARCH/$PROGRAM/bf-rt.json"
move_status=$?
if [ $move_status -ne 0 ]; then
    echo "Falha ao preparar configuracao do simulador."
    exit $move_status
fi

echo "Compilou com sucesso."
