#!/bin/sh
# Keep the historical entry point with the same staged installation as DKMS.
exec "$(dirname -- "$0")/dkms-install.sh" "$@"
