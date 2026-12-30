int extract_epub(const char *source, const char *destination);
// Extracts ZIP, RAR4, or RAR5 archives safely into a newly created directory.
// Returns 0 on success, -2 if encrypted, or -1 on error.
int extract_archive(const char *source, const char *destination);
