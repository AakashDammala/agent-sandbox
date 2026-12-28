#!/bin/sh
# Run by `asb` as the container's root after each start of a GPU sandbox (the agent user
# can't write /dev or /etc; root needs no capabilities for this, it owns both in here).
#  - /dev/nvidia* point into /dev/laptop-power-gpu, the host folder where the GPU lease
#    service (laptop-power) keeps the NVIDIA device nodes while the GPU is on. While it's off
#    the links lead nowhere and CUDA reports no device; when it turns on they work, with no
#    restart.
#  - The host's NVIDIA driver libraries, mounted in /usr/local/nvidia/lib, go into the
#    loader's cache (ldconfig also makes the .so.1 links), plus the .so links for linking.
set -e
for n in nvidiactl nvidia0 nvidia-uvm nvidia-uvm-tools; do
    ln -sfn laptop-power-gpu/$n /dev/$n
done
ldconfig
cd /usr/local/nvidia/lib
for l in libcuda libnvidia-ml libnvcuvid libnvidia-encode; do
    if [ -e $l.so.1 ]; then ln -sfn $l.so.1 $l.so; fi
done
