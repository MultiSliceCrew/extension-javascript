#pragma once

namespace hxjavascript
{
	typedef void (*CallHandler)(int id, const char *args);
	typedef void (*LoadHandler)(const char *name);
	typedef void (*PrintHandler)(const char *text);

	bool init();
	void setHandlers(CallHandler call, LoadHandler load, PrintHandler print);
	int createModule(const char *name);
	void destroyModule(int module);
	bool exec(int module, const char *source, const char *filename);
	bool eval(int module, const char *expression);
	int call(int module, const char *name, const char *argsJson);
	bool has(int module, const char *name);
	bool set(int module, const char *name, const char *json);
	const char *get(int module, const char *name);
	bool registerFunction(int module, const char *name, int id);
	const char *checkSyntax(const char *source, const char *filename);
	const char *result();
	const char *error();
	void returnValue(const char *json);
	void raiseError(const char *message);
	void provideModule(const char *source);
	void setTimeLimit(int milliseconds);
	void setMemoryLimit(int megabytes);
	int collect();
	int runJobs(int module);
	double memoryUsage();
	const char *version();
	const char *names(int module, bool callables);
}
