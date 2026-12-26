#include <stddef.h>
typedef void (*SettingsHandler)(void *context,const unsigned char *line,size_t length);
int readSettings(const char *file,int compressed,void *context,SettingsHandler handler);
