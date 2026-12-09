#define _POSIX_C_SOURCE 200809L // localtime_r under -std=c23 on glibc
#include "log.h"

#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <time.h>

static pthread_mutex_t g_log_lock = PTHREAD_MUTEX_INITIALIZER;
static char g_component[64] = "WORKER";
static const char *g_prompt = NULL;

void log_set_component(const char *name)
{
    pthread_mutex_lock(&g_log_lock);
    snprintf(g_component, sizeof g_component, "%s", name);
    pthread_mutex_unlock(&g_log_lock);
}

void log_set_prompt(const char *prompt)
{
    pthread_mutex_lock(&g_log_lock);
    if (g_prompt && !prompt) {
        fputs("\r\033[K", stdout); /* erase the prompt that is showing */
        fflush(stdout);
    }
    g_prompt = prompt;
    pthread_mutex_unlock(&g_log_lock);
}

void log_show_prompt(void)
{
    pthread_mutex_lock(&g_log_lock);
    if (g_prompt) {
        fputs(g_prompt, stdout);
        fflush(stdout);
    }
    pthread_mutex_unlock(&g_log_lock);
}

void log_line(const char *tag, const char *fmt, ...)
{
    char msg[1024];
    va_list ap;

    va_start(ap, fmt);
    vsnprintf(msg, sizeof msg, fmt, ap);
    va_end(ap);

    time_t now = time(NULL);
    struct tm tm;
    localtime_r(&now, &tm);

    pthread_mutex_lock(&g_log_lock);
    if (g_prompt) {
        fputs("\r\033[K", stdout); /* the log line replaces the prompt line */
    }
    printf("[%02d:%02d:%02d] [%s] %s\n", tm.tm_hour, tm.tm_min, tm.tm_sec,
           tag ? tag : g_component, msg);
    if (g_prompt) {
        fputs(g_prompt, stdout);
    }
    fflush(stdout);
    pthread_mutex_unlock(&g_log_lock);
}
