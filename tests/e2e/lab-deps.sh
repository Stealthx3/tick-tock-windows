#!/bin/sh
# SPDX-FileCopyrightText: Tick-Tock contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Lab helper (run inside a container, from this project's folder): builds the
# Qt-only parts (core and QML modules, no Plasma) of tick-tock-pie-engine,
# tick-tock-controls, tick-tock-input, tick-tock-themes and tick-tock-context-pies at their
# GitHub main and installs them into build-lab/deps/<image>/prefix, for a
# standalone build of this project:
#   cmake ... -DCMAKE_PREFIX_PATH=$PWD/build-lab/deps/<image>/prefix \
#             -DTICKTOCK_DEPS_QML_DIR=<the prefix's QML folder, printed below>
# The integration build does not need it. Sources are shared in
# build-lab/deps/src; an image that cannot reach GitHub builds the checkouts an
# earlier run left there.
set -eu
image="$1"
deps="${TICKTOCK_DEPS_DIR:-$PWD/build-lab/deps}" # the Dell lab: build-dell/deps
prefix="$deps/$image/prefix"
mkdir -p "$deps/src"
for repo in tick-tock-pie-engine tick-tock-controls tick-tock-input tick-tock-themes tick-tock-context-pies; do
    if [ -d "$deps/src/$repo/.git" ]; then
        git -C "$deps/src/$repo" pull -q --ff-only 2>/dev/null || echo "$repo: kept the existing checkout"
    else
        git clone -q --depth 1 "https://github.com/Stealthx3/$repo" "$deps/src/$repo"
    fi
    cmake -S "$deps/src/$repo" -B "$deps/$image/$repo" -G Ninja -DBUILD_TESTING=OFF -DTICKTOCK_BUILD_HOST=OFF \
        -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_PREFIX_PATH="$prefix" >/dev/null
    cmake --build "$deps/$image/$repo" >/dev/null
    cmake --install "$deps/$image/$repo" >/dev/null
    echo "built $repo $(git -C "$deps/src/$repo" rev-parse --short HEAD) for $image"
done
echo "QML: $(dirname "$(dirname "$(dirname "$(dirname "$(find "$prefix" -path '*/org/ticktock/pieengine/qmldir' | head -n 1)")")")")"
