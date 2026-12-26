// expand-rootfs - grow an MBR partition to the end of its device, online.
//
// The shipped sdcard.img is 436 MB, but it is written to SD cards of any
// size.  Growing the *partition* normally needs the partition table to be
// re-read, which the kernel refuses while the root filesystem is mounted.
// Instead this does what cloud-utils' growpart does:
//
//   1. rewrite the MBR entry (same start sector, new size),
//   2. tell the running kernel about it with BLKPG_RESIZE_PARTITION, which
//      updates the in-memory partition and its block device size without
//      re-reading the table,
//   3. the caller then runs resize2fs on the (still mounted) ext4 root.
//
// No reboot, no unmount.  Idempotent: if the partition already ends at the
// device end, nothing is written (exit code 3, so the caller can skip
// resize2fs).
//
// Usage: expand-rootfs <disk device> <partition number>
//        e.g. expand-rootfs /dev/mmcblk0 2
//
// Only DOS/MBR partition tables are handled (this image uses one); GPT is
// refused rather than half-done.

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <sys/ioctl.h>
#include <sys/stat.h>

#include <linux/blkpg.h>
#include <linux/fs.h>

#define SECTOR 512u
// Leave the partition on a 1 MiB boundary: some cards report slightly more
// capacity than they can actually address.
#define ALIGN_SECTORS 2048u

static uint32_t le32(const unsigned char *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
	       ((uint32_t)p[3] << 24);
}

static void put_le32(unsigned char *p, uint32_t v)
{
	p[0] = v & 0xFF;
	p[1] = (v >> 8) & 0xFF;
	p[2] = (v >> 16) & 0xFF;
	p[3] = (v >> 24) & 0xFF;
}

int main(int argc, char **argv)
{
	if (argc != 3)
	{
		fprintf(stderr, "usage: %s <disk device> <partition number>\n", argv[0]);
		return 2;
	}

	const char *dev = argv[1];
	const int part = atoi(argv[2]);
	if (part < 1 || part > 4)
	{
		fprintf(stderr, "expand-rootfs: %s: partition must be 1..4\n", dev);
		return 2;
	}

	int fd = open(dev, O_RDWR);
	if (fd < 0)
	{
		fprintf(stderr, "expand-rootfs: %s: %s\n", dev, strerror(errno));
		return 1;
	}

	uint64_t devBytes = 0;
	if (ioctl(fd, BLKGETSIZE64, &devBytes) != 0 || devBytes == 0)
	{
		// Not a block device - e.g. an image file.  Useful to prepare a card
		// image offline; the BLKPG step below only works on a real device.
		struct stat st;
		if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0)
		{
			fprintf(stderr, "expand-rootfs: %s: cannot read size: %s\n", dev, strerror(errno));
			close(fd);
			return 1;
		}
		devBytes = (uint64_t)st.st_size;
	}
	const uint64_t totalSectors = devBytes / SECTOR;

	unsigned char mbr[SECTOR];
	if (pread(fd, mbr, sizeof mbr, 0) != (ssize_t)sizeof mbr)
	{
		fprintf(stderr, "expand-rootfs: %s: cannot read MBR\n", dev);
		close(fd);
		return 1;
	}
	if (mbr[510] != 0x55 || mbr[511] != 0xAA)
	{
		fprintf(stderr, "expand-rootfs: %s: no MBR signature\n", dev);
		close(fd);
		return 1;
	}

	// Refuse GPT (protective MBR) - growing it is a different job.
	for (int i = 0; i < 4; ++i)
	{
		if (mbr[446 + 16 * i + 4] == 0xEE)
		{
			fprintf(stderr, "expand-rootfs: %s: GPT partition table, not supported\n", dev);
			close(fd);
			return 1;
		}
	}

	unsigned char *entry = mbr + 446 + 16 * (part - 1);
	if (entry[4] == 0)
	{
		fprintf(stderr, "expand-rootfs: %s: partition %d is empty\n", dev, part);
		close(fd);
		return 1;
	}

	const uint32_t start = le32(entry + 8);
	const uint32_t oldSize = le32(entry + 12);

	// Never run into another partition that starts after ours.
	uint64_t end = totalSectors;
	for (int i = 0; i < 4; ++i)
	{
		const unsigned char *e = mbr + 446 + 16 * i;
		if (e[4] == 0 || i == part - 1)
			continue;
		const uint64_t otherStart = le32(e + 8);
		if (otherStart > start && otherStart < end)
			end = otherStart;
	}

	if (end <= start + ALIGN_SECTORS)
	{
		fprintf(stderr, "expand-rootfs: %s: no room behind partition %d\n", dev, part);
		close(fd);
		return 1;
	}

	uint64_t newSize = (end - start) & ~((uint64_t)ALIGN_SECTORS - 1);
	if (newSize > 0xFFFFFFFFull) // MBR counts sectors in 32 bits
		newSize = 0xFFFFFFFFull;

	if (newSize <= oldSize)
	{
		printf("expand-rootfs: %s%d already spans the device (%u sectors, %u MB)\n",
		       dev, part, oldSize, (unsigned)((uint64_t)oldSize * SECTOR >> 20));
		close(fd);
		return 3; // nothing to do
	}

	unsigned char oldEntry[16];
	memcpy(oldEntry, entry, sizeof oldEntry);

	put_le32(entry + 12, (uint32_t)newSize);
	// End CHS: partitions beyond 8 GB (or 1024 cylinders) use the maximum.
	entry[5] = 0xFE;
	entry[6] = 0xFF;
	entry[7] = 0xFF;

	if (pwrite(fd, mbr, sizeof mbr, 0) != (ssize_t)sizeof mbr)
	{
		fprintf(stderr, "expand-rootfs: %s: cannot write MBR: %s\n", dev, strerror(errno));
		close(fd);
		return 1;
	}
	fsync(fd);

	struct blkpg_partition bp;
	memset(&bp, 0, sizeof bp);
	bp.start = (long long)start * SECTOR;
	bp.length = (long long)newSize * SECTOR;
	bp.pno = part;

	struct blkpg_ioctl_arg arg;
	memset(&arg, 0, sizeof arg);
	arg.op = BLKPG_RESIZE_PARTITION;
	arg.datalen = sizeof bp;
	arg.data = &bp;

	if (ioctl(fd, BLKPG, &arg) != 0)
	{
		// Put the old entry back: the on-disk table must never promise more
		// than the running kernel has, or the next boot would mount a
		// partition larger than the filesystem was resized to.
		fprintf(stderr, "expand-rootfs: %s%d: BLKPG resize failed: %s - MBR restored\n",
		        dev, part, strerror(errno));
		memcpy(entry, oldEntry, sizeof oldEntry);
		if (pwrite(fd, mbr, sizeof mbr, 0) == (ssize_t)sizeof mbr)
			fsync(fd);
		close(fd);
		return 1;
	}

	printf("expand-rootfs: %s%d: %u -> %u sectors (%u -> %u MB)\n", dev, part,
	       oldSize, (uint32_t)newSize,
	       (unsigned)((uint64_t)oldSize * SECTOR >> 20),
	       (unsigned)((uint64_t)newSize * SECTOR >> 20));
	close(fd);
	return 0;
}
