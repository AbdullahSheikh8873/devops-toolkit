# Role: swap

Creates a **swap file** of a given size, activates it now and at boot, and tunes swappiness.
Useful on small cloud VMs (`t3.micro`, `Standard_B2ats_v2`) where a build or upgrade can run out of memory.

## What it does

- Creates the file with `fallocate`, `chmod 0600`, `mkswap` (only when missing).
- Changing `swap_file_size_mb` deactivates, deletes and recreates the file.
- Activates it (`swapon`) and adds it to `/etc/fstab`; `swap_enabled: false` reverses all of it.
- Persists `vm.swappiness` / `vm.vfs_cache_pressure` in `/etc/sysctl.d/60-ansible-swap.conf`.
- Inside containers the file is created but not activated (the kernel belongs to the host).

## Variables

| Variable | Default | Description |
|---|---|---|
| `swap_enabled` | `true` | Create (true) or remove (false) |
| `swap_file_path` | `/swapfile` | File path |
| `swap_file_size_mb` | `1024` | Size in MiB |
| `swap_swappiness` | `10` | `vm.swappiness` |
| `swap_vfs_cache_pressure` | `50` | `vm.vfs_cache_pressure` |

## Notes

- Never on Kubernetes nodes (kubelet expects swap off).
- `fallocate` swap files work on ext4 / xfs (the cloud image defaults), not on btrfs.
- Tags: `swap`.
