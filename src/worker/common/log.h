#ifndef COMMON_LOG_H
#define COMMON_LOG_H

/*
 * Central logging. Every state change goes through log_line(),
 * which prefixes a [HH:MM:SS] timestamp and a component tag.
 *
 *   log_line(NULL, "Job %d ASSIGNED, forking...", id);
 *       -> [14:03:22] [WORKER 1002] Job 2 ASSIGNED, forking...
 *   log_line("ERROR", "Job %d Failed. Diagnosis: %s.", id, why);
 *       -> [14:03:25] [ERROR] Job 2 Failed. Diagnosis: ...
 */

/* Set the default tag, e.g. "SCHEDULER", "WORKER" or "WORKER 1001". */
void log_set_component(const char *name);

/* Interactive prompt (e.g. "worker> "), or NULL to turn it off. While set,
 * every log line clears the prompt line, prints, and redraws the prompt.
 * Turning it off clears a prompt that is showing. */
void log_set_prompt(const char *prompt);

/* Print the prompt again (after a command that logged nothing). */
void log_show_prompt(void);

/* tag == NULL uses the component set above. Thread-safe. */
void log_line(const char *tag, const char *fmt, ...)
    __attribute__((format(printf, 2, 3)));

#endif /* COMMON_LOG_H */
