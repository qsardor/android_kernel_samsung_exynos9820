#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/dm-ioctl.h>

static void init_hdr(struct dm_ioctl *io, size_t sz, const char *name, uint32_t flags) {
    memset(io, 0, sz);
    io->version[0] = 4;
    io->version[1] = 0;
    io->version[2] = 0;
    io->data_size = sz;
    io->data_start = sizeof(struct dm_ioctl);
    io->flags = flags;
    if (name) {
        snprintf(io->name, DM_NAME_LEN, "%s", name);
    }
}

int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "remove") == 0) {
        int fd = open("/dev/device-mapper", O_RDWR);
        if (fd < 0) { perror("open /dev/device-mapper"); return 1; }
        char buf[4096];
        struct dm_ioctl *io = (struct dm_ioctl *)buf;
        init_hdr(io, sizeof(buf), argv[2], 0);
        if (ioctl(fd, DM_DEV_REMOVE, io) < 0) {
            perror("DM_DEV_REMOVE");
            close(fd);
            return 1;
        }
        printf("Removed %s\n", argv[2]);
        close(fd);
        return 0;
    }
    if (argc < 5) {
        fprintf(stderr, "Usage: %s <name> <dev> <start_sector> <num_sectors> [ro|rw]\n       %s remove <name>\n", argv[0], argv[0]);
        return 1;
    }
    const char *name = argv[1];
    const char *dev = argv[2];
    uint64_t start_sec = strtoull(argv[3], NULL, 0);
    uint64_t num_sec = strtoull(argv[4], NULL, 0);
    uint32_t ro_flag = (argc >= 6 && strcmp(argv[5], "ro") == 0) ? DM_READONLY_FLAG : 0;

    int fd = open("/dev/device-mapper", O_RDWR);
    if (fd < 0) { perror("open /dev/device-mapper"); return 1; }

    char buf[4096];
    struct dm_ioctl *io = (struct dm_ioctl *)buf;

    init_hdr(io, sizeof(buf), name, 0);
    if (ioctl(fd, DM_DEV_CREATE, io) < 0) {
        perror("DM_DEV_CREATE");
        close(fd);
        return 1;
    }

    init_hdr(io, sizeof(buf), name, ro_flag);
    io->target_count = 1;
    struct dm_target_spec *tgt = (struct dm_target_spec *)(buf + sizeof(struct dm_ioctl));
    tgt->sector_start = 0;
    tgt->length = num_sec;
    snprintf(tgt->target_type, DM_MAX_TYPE_NAME, "linear");
    char *params = (char *)(tgt + 1);
    int plen = snprintf(params, sizeof(buf) - ((char *)params - buf), "%s %llu", dev, (unsigned long long)start_sec);
    size_t next_off = ((char *)params - buf) + plen + 1;
    next_off = (next_off + 7) & ~7;
    tgt->next = next_off - sizeof(struct dm_ioctl);

    if (ioctl(fd, DM_TABLE_LOAD, io) < 0) {
        perror("DM_TABLE_LOAD");
        close(fd);
        return 1;
    }

    init_hdr(io, sizeof(buf), name, 0);
    if (ioctl(fd, DM_DEV_SUSPEND, io) < 0) {
        perror("DM_DEV_SUSPEND");
        close(fd);
        return 1;
    }

    printf("Mapped %s -> dev_nr=%u:%u\n", name, (io->dev >> 8) & 0xfff, io->dev & 0xff);
    close(fd);
    return 0;
}
