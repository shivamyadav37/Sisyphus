#include "ArchiveReader.h"
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>
#include <errno.h>

// Stable libarchive ABI. The macOS SDK ships the library without public headers.
struct archive;
struct archive_entry;
extern struct archive *archive_read_new(void);
extern int archive_read_support_format_zip(struct archive *);
extern int archive_read_open_filename(struct archive *, const char *, size_t);
extern int archive_read_next_header(struct archive *, struct archive_entry **);
extern ssize_t archive_read_data(struct archive *, void *, size_t);
extern int archive_read_free(struct archive *);
extern const char *archive_entry_pathname(struct archive_entry *);
extern mode_t archive_entry_filetype(struct archive_entry *);
extern const char *archive_entry_hardlink(struct archive_entry *);

// Destination is a newly created private directory. Never follow archive links.
int extract_epub(const char *source, const char *destination) {
    struct archive *reader = archive_read_new();
    struct archive_entry *entry;
    int status = -1, count = 0;
    uint64_t total = 0;
    if (!reader) return -1;
    archive_read_support_format_zip(reader);
    if (archive_read_open_filename(reader, source, 65536) != 0) goto finish;
    int next;
    while ((next = archive_read_next_header(reader, &entry)) == 0) {
        char path[PATH_MAX], buffer[65536];
        const char *name = archive_entry_pathname(entry);
        mode_t type = archive_entry_filetype(entry);
        if (++count > 30000 || !name || !*name || *name == '/' || strchr(name, '\\') ||
            (type != S_IFREG && type != S_IFDIR) || archive_entry_hardlink(entry)) goto finish;
        if (snprintf(path, sizeof path, "%s/%s", destination, name) >= sizeof path) goto finish;
        char *part = path + strlen(destination) + 1;
        while (*part) {
            char *slash = strchr(part, '/');
            size_t length = slash ? (size_t)(slash - part) : strlen(part);
            if ((length == 2 && !strncmp(part, "..", 2)) || !length) goto finish;
            if (!slash) break;
            *slash = 0;
            if (mkdir(path, 0700) && errno != EEXIST) goto finish;
            *slash = '/';
            part = slash + 1;
        }
        if (type == S_IFDIR) {
            if (mkdir(path, 0700) && errno != EEXIST) goto finish;
            continue;
        }
        int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
        if (fd < 0) goto finish;
        ssize_t n;
        while ((n = archive_read_data(reader, buffer, sizeof buffer)) > 0) {
            total += n;
            if (total > (uint64_t)1024*1024*1024 || write(fd, buffer, n) != n) {
                close(fd);
                goto finish;
            }
        }
        if (close(fd) || n < 0) goto finish;
    }
    if (next == 1) status = 0;
finish:
    archive_read_free(reader);
    return status;
}
