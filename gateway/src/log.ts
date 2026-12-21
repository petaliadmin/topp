/** Journal JSON sur une ligne, lisible par Docker et les hébergeurs. */
export type LogLevel = 'info' | 'warn' | 'error';

export interface Logger {
  log(level: LogLevel, event: string, data?: Record<string, unknown>): void;
}

export const jsonLogger: Logger = {
  log(level, event, data = {}) {
    const line = JSON.stringify({ time: new Date().toISOString(), level, event, ...data });
    if (level === 'error') console.error(line);
    else console.log(line);
  },
};

export const silentLogger: Logger = { log() {} };
