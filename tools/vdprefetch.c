/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * vdprefetch — Lightweight parallel page-cache preloader for VeraDroid Mini.
 * Sequentially prefetches hot Android framework + WeRead files into Linux
 * page cache using posix_fadvise(SEQUENTIAL|WILLNEED) and 256KB sequential
 * reads, turning thousands of slow 4KB random eMMC reads during cold boot
 * into fast sequential DMA transfers while respecting a strict RAM budget.
 *
 * Optional --mlock-mb <N> (for >= 900 MB Kindles): after prefetching, forks
 * a lightweight background holder that mmaps and mlocks the hottest ART /
 * framework shared libraries (prioritizing libart.so and boot-framework.oat)
 * up to N MB so they are never evicted under page-cache pressure. Safely
 * ignores ENOMEM/EPERM and releases all mappings cleanly on SIGTERM.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#define CHUNK_SIZE (256 * 1024)
#define MAX_MLOCK_MAPS 64

static volatile sig_atomic_t g_stop = 0;

static void on_stop_signal(int sig) {
    (void)sig;
    g_stop = 1;
}

static long mem_available_kb(void) {
    FILE *fp = fopen("/proc/meminfo", "r");
    if (!fp) return -1;
    char line[256];
    long avail = -1, memfree = 0, cached = 0, buffers = 0;
    while (fgets(line, sizeof(line), fp)) {
        if (strncmp(line, "MemAvailable:", 13) == 0) {
            avail = strtol(line + 13, NULL, 10);
            break;
        } else if (strncmp(line, "MemFree:", 8) == 0) {
            memfree = strtol(line + 8, NULL, 10);
        } else if (strncmp(line, "Cached:", 7) == 0) {
            cached = strtol(line + 7, NULL, 10);
        } else if (strncmp(line, "Buffers:", 8) == 0) {
            buffers = strtol(line + 8, NULL, 10);
        }
    }
    fclose(fp);
    if (avail >= 0) return avail;
    return memfree + cached + buffers;
}

static size_t prefetch_file(const char *path, size_t remaining, char *buf) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;

    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0) {
        close(fd);
        return 0;
    }

    size_t target = (size_t)st.st_size;
    if (target > remaining) target = remaining;

#ifdef POSIX_FADV_SEQUENTIAL
    posix_fadvise(fd, 0, (off_t)target, POSIX_FADV_SEQUENTIAL);
#endif
#ifdef POSIX_FADV_WILLNEED
    posix_fadvise(fd, 0, (off_t)target, POSIX_FADV_WILLNEED);
#endif

    size_t done = 0;
    while (done < target) {
        size_t want = target - done;
        if (want > CHUNK_SIZE) want = CHUNK_SIZE;
        ssize_t n = read(fd, buf, want);
        if (n <= 0) break;
        done += (size_t)n;
    }

    close(fd);
    return done;
}

static const char *base_name(const char *path) {
    const char *slash = strrchr(path, '/');
    return slash ? slash + 1 : path;
}

static int is_hot_mlock_lib(const char *path) {
    const char *b = base_name(path);
    return strcmp(b, "libart.so") == 0 || strcmp(b, "boot-framework.oat") == 0;
}

static void run_mlock_daemon(char **files, int nfiles, size_t mlock_bytes, const char *pidfile) {
    pid_t pid = fork();
    if (pid != 0) {
        /* Parent returns immediately (or fork failed); never block boot */
        return;
    }

    setsid();
    int devnull = open("/dev/null", O_RDWR);
    if (devnull >= 0) {
        dup2(devnull, STDIN_FILENO);
        dup2(devnull, STDOUT_FILENO);
        dup2(devnull, STDERR_FILENO);
        if (devnull > STDERR_FILENO) close(devnull);
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_stop_signal;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);

    struct rlimit rl;
    rl.rlim_cur = RLIM_INFINITY;
    rl.rlim_max = RLIM_INFINITY;
    (void)setrlimit(RLIMIT_MEMLOCK, &rl);

    int oom_fd = open("/proc/self/oom_score_adj", O_WRONLY | O_CLOEXEC);
    if (oom_fd >= 0) {
        ssize_t wr = write(oom_fd, "300\n", 4);
        (void)wr;
        close(oom_fd);
    }

    void *maps[MAX_MLOCK_MAPS];
    size_t lens[MAX_MLOCK_MAPS];
    int nmaps = 0;
    size_t locked = 0;
    long page_sz = sysconf(_SC_PAGESIZE);
    if (page_sz <= 0) page_sz = 4096;

    /* Pass 0: prioritize libart.so & boot-framework.oat; Pass 1: remaining files */
    int stop_locking = 0;
    for (int pass = 0; pass < 2 && !stop_locking && locked < mlock_bytes && nmaps < MAX_MLOCK_MAPS; pass++) {
        for (int idx = 0; idx < nfiles && !stop_locking && locked < mlock_bytes && nmaps < MAX_MLOCK_MAPS; idx++) {
            int hot = is_hot_mlock_lib(files[idx]);
            if ((pass == 0 && !hot) || (pass == 1 && hot)) continue;

            int fd = open(files[idx], O_RDONLY | O_CLOEXEC);
            if (fd < 0) continue;

            struct stat st;
            if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0) {
                close(fd);
                continue;
            }

            size_t want = (size_t)st.st_size;
            size_t rem = mlock_bytes - locked;
            if (want > rem) {
                want = rem & ~((size_t)page_sz - 1);
            }
            if (want == 0) {
                close(fd);
                continue;
            }

            void *addr = mmap(NULL, want, PROT_READ, MAP_SHARED, fd, 0);
            close(fd);
            if (addr == MAP_FAILED) continue;

            if (mlock(addr, want) != 0) {
                int err = errno;
                munmap(addr, want);
                if (err == ENOMEM || err == EPERM) {
                    stop_locking = 1;
                }
                continue;
            }

            maps[nmaps] = addr;
            lens[nmaps] = want;
            nmaps++;
            locked += want;
        }
    }

    if (nmaps == 0) {
        if (pidfile && pidfile[0]) unlink(pidfile);
        _exit(0);
    }

    if (pidfile && pidfile[0]) {
        FILE *pf = fopen(pidfile, "w");
        if (pf) {
            fprintf(pf, "%ld\n", (long)getpid());
            fclose(pf);
        }
    }

    while (!g_stop) {
        pause();
    }

    for (int j = 0; j < nmaps; j++) {
        munlock(maps[j], lens[j]);
        munmap(maps[j], lens[j]);
    }
    if (pidfile && pidfile[0]) unlink(pidfile);
    _exit(0);
}

int main(int argc, char **argv) {
    size_t budget_mb = 64;
    long min_avail_mb = 48;
    size_t mlock_mb = 0;
    const char *pidfile = NULL;
    int i = 1;

    while (i < argc && argv[i][0] == '-') {
        if (strcmp(argv[i], "-m") == 0 && i + 1 < argc) {
            long v = strtol(argv[++i], NULL, 10);
            if (v > 0 && v <= 512) budget_mb = (size_t)v;
        } else if (strcmp(argv[i], "-f") == 0 && i + 1 < argc) {
            long v = strtol(argv[++i], NULL, 10);
            if (v >= 16 && v <= 512) min_avail_mb = v;
        } else if (strcmp(argv[i], "--mlock-mb") == 0 && i + 1 < argc) {
            long v = strtol(argv[++i], NULL, 10);
            if (v > 0 && v <= 64) mlock_mb = (size_t)v;
        } else if (strcmp(argv[i], "--pidfile") == 0 && i + 1 < argc) {
            pidfile = argv[++i];
        } else {
            break;
        }
        i++;
    }

    if (i >= argc) return 0;

    int first_file = i;
    int nfiles = argc - first_file;

    char *buf = (char *)malloc(CHUNK_SIZE);
    if (!buf) return 1;

    size_t budget_bytes = budget_mb * 1024UL * 1024UL;
    size_t total_read = 0;
    int files_ok = 0;

    for (; i < argc && total_read < budget_bytes; i++) {
        long avail_kb = mem_available_kb();
        if (avail_kb > 0 && avail_kb < min_avail_mb * 1024L) {
            break;
        }
        size_t got = prefetch_file(argv[i], budget_bytes - total_read, buf);
        if (got > 0) {
            total_read += got;
            files_ok++;
        }
    }

    free(buf);
    printf("vdprefetch: %d files, %lu KB%s\n", files_ok, (unsigned long)(total_read / 1024UL),
           mlock_mb > 0 ? " (mlock requested)" : "");
    fflush(stdout);

    if (mlock_mb > 0) {
        long avail_kb = mem_available_kb();
        if (avail_kb < 0 || avail_kb >= (min_avail_mb + (long)mlock_mb) * 1024L) {
            run_mlock_daemon(&argv[first_file], nfiles, mlock_mb * 1024UL * 1024UL, pidfile);
        }
    }

    return 0;
}
