#ifndef CL_DYN_H
#define CL_DYN_H

// Minimal OpenCL 1.x binding used by the miner.
//
// OpenCL headers / import libraries are not installed on every machine, so the
// runtime is loaded dynamically (OpenCL.dll on Windows, libOpenCL.so elsewhere)
// and this header only declares the handful of entry points we use.
// All the wrappers are `static inline`, so V's generated C can call them
// directly without a separate C file.

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

typedef int32_t cl_int;
typedef uint32_t cl_uint;
typedef uint64_t cl_bitfield;
typedef cl_bitfield cl_device_type;
typedef cl_bitfield cl_mem_flags;
typedef cl_bitfield cl_command_queue_properties;

typedef struct _cl_platform_id *cl_platform_id;
typedef struct _cl_device_id *cl_device_id;
typedef struct _cl_context *cl_context;
typedef struct _cl_command_queue *cl_command_queue;
typedef struct _cl_mem *cl_mem;
typedef struct _cl_program *cl_program;
typedef struct _cl_kernel *cl_kernel;
typedef struct _cl_event *cl_event;

#define CLX_SUCCESS 0
#define CLX_TRUE 1
#define CLX_FALSE 0

#define CLX_DEVICE_TYPE_GPU 0x00000004
#define CLX_PLATFORM_NAME 0x0902
#define CLX_DEVICE_NAME 0x102B
#define CLX_DEVICE_MAX_COMPUTE_UNITS 0x1002
#define CLX_DEVICE_MAX_WORK_GROUP_SIZE 0x1004
#define CLX_PROGRAM_BUILD_LOG 0x1183
#define CLX_MEM_READ_WRITE 0x00000001
#define CLX_MEM_WRITE_ONLY 0x00000002
#define CLX_MEM_READ_ONLY 0x00000004

typedef cl_int (*clx_pfn_GetPlatformIDs)(cl_uint, cl_platform_id *, cl_uint *);
typedef cl_int (*clx_pfn_GetPlatformInfo)(cl_platform_id, cl_uint, size_t, void *, size_t *);
typedef cl_int (*clx_pfn_GetDeviceIDs)(cl_platform_id, cl_device_type, cl_uint, cl_device_id *, cl_uint *);
typedef cl_int (*clx_pfn_GetDeviceInfo)(cl_device_id, cl_uint, size_t, void *, size_t *);
typedef cl_context (*clx_pfn_CreateContext)(const void *, cl_uint, const cl_device_id *, void *, void *, cl_int *);
typedef cl_command_queue (*clx_pfn_CreateCommandQueue)(cl_context, cl_device_id, cl_command_queue_properties, cl_int *);
typedef cl_program (*clx_pfn_CreateProgramWithSource)(cl_context, cl_uint, const char **, const size_t *, cl_int *);
typedef cl_int (*clx_pfn_BuildProgram)(cl_program, cl_uint, const cl_device_id *, const char *, void *, void *);
typedef cl_int (*clx_pfn_GetProgramBuildInfo)(cl_program, cl_device_id, cl_uint, size_t, void *, size_t *);
typedef cl_kernel (*clx_pfn_CreateKernel)(cl_program, const char *, cl_int *);
typedef cl_mem (*clx_pfn_CreateBuffer)(cl_context, cl_mem_flags, size_t, void *, cl_int *);
typedef cl_int (*clx_pfn_SetKernelArg)(cl_kernel, cl_uint, size_t, const void *);
typedef cl_int (*clx_pfn_EnqueueWriteBuffer)(cl_command_queue, cl_mem, cl_uint, size_t, size_t, const void *, cl_uint, const cl_event *, cl_event *);
typedef cl_int (*clx_pfn_EnqueueReadBuffer)(cl_command_queue, cl_mem, cl_uint, size_t, size_t, void *, cl_uint, const cl_event *, cl_event *);
typedef cl_int (*clx_pfn_EnqueueNDRangeKernel)(cl_command_queue, cl_kernel, cl_uint, const size_t *, const size_t *, const size_t *, cl_uint, const cl_event *, cl_event *);
typedef cl_int (*clx_pfn_Finish)(cl_command_queue);
typedef cl_int (*clx_pfn_ReleaseMemObject)(cl_mem);
typedef cl_int (*clx_pfn_ReleaseKernel)(cl_kernel);
typedef cl_int (*clx_pfn_ReleaseProgram)(cl_program);
typedef cl_int (*clx_pfn_ReleaseCommandQueue)(cl_command_queue);
typedef cl_int (*clx_pfn_ReleaseContext)(cl_context);

static void *clx_lib;
static int clx_state; // 0 = not loaded, 1 = loaded, -1 = failed

static clx_pfn_GetPlatformIDs clx_GetPlatformIDs;
static clx_pfn_GetPlatformInfo clx_GetPlatformInfo;
static clx_pfn_GetDeviceIDs clx_GetDeviceIDs;
static clx_pfn_GetDeviceInfo clx_GetDeviceInfo;
static clx_pfn_CreateContext clx_CreateContext;
static clx_pfn_CreateCommandQueue clx_CreateCommandQueue;
static clx_pfn_CreateProgramWithSource clx_CreateProgramWithSource;
static clx_pfn_BuildProgram clx_BuildProgram;
static clx_pfn_GetProgramBuildInfo clx_GetProgramBuildInfo;
static clx_pfn_CreateKernel clx_CreateKernel;
static clx_pfn_CreateBuffer clx_CreateBuffer;
static clx_pfn_SetKernelArg clx_SetKernelArg;
static clx_pfn_EnqueueWriteBuffer clx_EnqueueWriteBuffer;
static clx_pfn_EnqueueReadBuffer clx_EnqueueReadBuffer;
static clx_pfn_EnqueueNDRangeKernel clx_EnqueueNDRangeKernel;
static clx_pfn_Finish clx_Finish;
static clx_pfn_ReleaseMemObject clx_ReleaseMemObject;
static clx_pfn_ReleaseKernel clx_ReleaseKernel;
static clx_pfn_ReleaseProgram clx_ReleaseProgram;
static clx_pfn_ReleaseCommandQueue clx_ReleaseCommandQueue;
static clx_pfn_ReleaseContext clx_ReleaseContext;

static void *clx_sym(const char *name) {
#ifdef _WIN32
	return (void *)GetProcAddress((HMODULE)clx_lib, name);
#else
	return dlsym(clx_lib, name);
#endif
}

static inline int clx_load(void) {
	if (clx_state != 0)
		return clx_state > 0 ? 0 : -1;
#ifdef _WIN32
	clx_lib = (void *)LoadLibraryA("OpenCL.dll");
#else
	clx_lib = dlopen("libOpenCL.so", RTLD_LAZY);
	if (!clx_lib)
		clx_lib = dlopen("libOpenCL.so.1", RTLD_LAZY);
#endif
	if (!clx_lib) {
		clx_state = -1;
		return -1;
	}
	clx_GetPlatformIDs = (clx_pfn_GetPlatformIDs)clx_sym("clGetPlatformIDs");
	clx_GetPlatformInfo = (clx_pfn_GetPlatformInfo)clx_sym("clGetPlatformInfo");
	clx_GetDeviceIDs = (clx_pfn_GetDeviceIDs)clx_sym("clGetDeviceIDs");
	clx_GetDeviceInfo = (clx_pfn_GetDeviceInfo)clx_sym("clGetDeviceInfo");
	clx_CreateContext = (clx_pfn_CreateContext)clx_sym("clCreateContext");
	clx_CreateCommandQueue = (clx_pfn_CreateCommandQueue)clx_sym("clCreateCommandQueue");
	clx_CreateProgramWithSource = (clx_pfn_CreateProgramWithSource)clx_sym("clCreateProgramWithSource");
	clx_BuildProgram = (clx_pfn_BuildProgram)clx_sym("clBuildProgram");
	clx_GetProgramBuildInfo = (clx_pfn_GetProgramBuildInfo)clx_sym("clGetProgramBuildInfo");
	clx_CreateKernel = (clx_pfn_CreateKernel)clx_sym("clCreateKernel");
	clx_CreateBuffer = (clx_pfn_CreateBuffer)clx_sym("clCreateBuffer");
	clx_SetKernelArg = (clx_pfn_SetKernelArg)clx_sym("clSetKernelArg");
	clx_EnqueueWriteBuffer = (clx_pfn_EnqueueWriteBuffer)clx_sym("clEnqueueWriteBuffer");
	clx_EnqueueReadBuffer = (clx_pfn_EnqueueReadBuffer)clx_sym("clEnqueueReadBuffer");
	clx_EnqueueNDRangeKernel = (clx_pfn_EnqueueNDRangeKernel)clx_sym("clEnqueueNDRangeKernel");
	clx_Finish = (clx_pfn_Finish)clx_sym("clFinish");
	clx_ReleaseMemObject = (clx_pfn_ReleaseMemObject)clx_sym("clReleaseMemObject");
	clx_ReleaseKernel = (clx_pfn_ReleaseKernel)clx_sym("clReleaseKernel");
	clx_ReleaseProgram = (clx_pfn_ReleaseProgram)clx_sym("clReleaseProgram");
	clx_ReleaseCommandQueue = (clx_pfn_ReleaseCommandQueue)clx_sym("clReleaseCommandQueue");
	clx_ReleaseContext = (clx_pfn_ReleaseContext)clx_sym("clReleaseContext");
	if (!clx_GetPlatformIDs || !clx_GetDeviceIDs || !clx_CreateContext || !clx_CreateCommandQueue ||
	    !clx_CreateProgramWithSource || !clx_BuildProgram || !clx_CreateKernel || !clx_CreateBuffer ||
	    !clx_SetKernelArg || !clx_EnqueueWriteBuffer || !clx_EnqueueReadBuffer ||
	    !clx_EnqueueNDRangeKernel || !clx_Finish) {
		clx_state = -1;
		return -1;
	}
	clx_state = 1;
	return 0;
}

static inline int clx_platform_count(void) {
	cl_uint n = 0;
	if (clx_load() != 0)
		return -1;
	if (clx_GetPlatformIDs(0, NULL, &n) != CLX_SUCCESS)
		return -1;
	return (int)n;
}

static inline int clx_platform_name(int idx, unsigned char *out, int outlen) {
	cl_platform_id ids[16];
	cl_uint n = 0;
	if (clx_load() != 0 || !clx_GetPlatformInfo)
		return -1;
	if (clx_GetPlatformIDs(16, ids, &n) != CLX_SUCCESS)
		return -1;
	if (idx < 0 || idx >= (int)n || !out || outlen <= 0)
		return -1;
	memset(out, 0, (size_t)outlen);
	return clx_GetPlatformInfo(ids[idx], CLX_PLATFORM_NAME, (size_t)outlen, out, NULL) == CLX_SUCCESS ? 0 : -1;
}

static inline int clx_device_count(int platform) {
	cl_platform_id ids[16];
	cl_uint n = 0, dn = 0;
	if (clx_load() != 0)
		return -1;
	if (clx_GetPlatformIDs(16, ids, &n) != CLX_SUCCESS)
		return -1;
	if (platform < 0 || platform >= (int)n)
		return -1;
	if (clx_GetDeviceIDs(ids[platform], CLX_DEVICE_TYPE_GPU, 0, NULL, &dn) != CLX_SUCCESS)
		return 0;
	return (int)dn;
}

static inline cl_device_id clx_device_id(int platform, int device) {
	cl_platform_id ids[16];
	cl_uint n = 0;
	cl_device_id dev = NULL;
	if (clx_load() != 0)
		return NULL;
	if (clx_GetPlatformIDs(16, ids, &n) != CLX_SUCCESS)
		return NULL;
	if (platform < 0 || platform >= (int)n)
		return NULL;
	if (clx_GetDeviceIDs(ids[platform], CLX_DEVICE_TYPE_GPU, (cl_uint)(device + 1), &dev, NULL) != CLX_SUCCESS)
		return NULL;
	return dev;
}

static inline int clx_device_name(int platform, int device, unsigned char *out, int outlen) {
	cl_device_id dev = clx_device_id(platform, device);
	if (!dev || !out || outlen <= 0 || !clx_GetDeviceInfo)
		return -1;
	memset(out, 0, (size_t)outlen);
	return clx_GetDeviceInfo(dev, CLX_DEVICE_NAME, (size_t)outlen, out, NULL) == CLX_SUCCESS ? 0 : -1;
}

static inline int clx_device_cus(int platform, int device) {
	cl_device_id dev = clx_device_id(platform, device);
	cl_uint v = 0;
	if (!dev || !clx_GetDeviceInfo)
		return -1;
	if (clx_GetDeviceInfo(dev, CLX_DEVICE_MAX_COMPUTE_UNITS, sizeof(v), &v, NULL) != CLX_SUCCESS)
		return -1;
	return (int)v;
}

static inline int clx_device_max_wg(int platform, int device) {
	cl_device_id dev = clx_device_id(platform, device);
	size_t v = 0;
	if (!dev || !clx_GetDeviceInfo)
		return -1;
	if (clx_GetDeviceInfo(dev, CLX_DEVICE_MAX_WORK_GROUP_SIZE, sizeof(v), &v, NULL) != CLX_SUCCESS)
		return -1;
	return (int)v;
}

static inline void *clx_context(int platform, int device, int *err) {
	cl_device_id dev = clx_device_id(platform, device);
	if (!dev) {
		if (err)
			*err = -1;
		return NULL;
	}
	cl_int e = 0;
	cl_context ctx = clx_CreateContext(NULL, 1, &dev, NULL, NULL, &e);
	if (err)
		*err = (int)e;
	return (void *)ctx;
}

static inline void *clx_queue(void *ctx, int platform, int device, int *err) {
	cl_device_id dev = clx_device_id(platform, device);
	if (!dev) {
		if (err)
			*err = -1;
		return NULL;
	}
	cl_int e = 0;
	cl_command_queue q = clx_CreateCommandQueue((cl_context)ctx, dev, 0, &e);
	if (err)
		*err = (int)e;
	return (void *)q;
}

static inline void *clx_program(void *ctx, int platform, int device, const unsigned char *src, int *err, unsigned char *log, int loglen) {
	cl_device_id dev = clx_device_id(platform, device);
	const char *csrc = (const char *)src;
	cl_int e = 0;
	if (!dev) {
		if (err)
			*err = -1;
		return NULL;
	}
	cl_program p = clx_CreateProgramWithSource((cl_context)ctx, 1, &csrc, NULL, &e);
	if (!p) {
		if (err)
			*err = (int)e;
		return NULL;
	}
	e = clx_BuildProgram(p, 1, &dev, "", NULL, NULL);
	if (e != CLX_SUCCESS) {
		if (log && loglen > 0 && clx_GetProgramBuildInfo) {
			memset(log, 0, (size_t)loglen);
			clx_GetProgramBuildInfo(p, dev, CLX_PROGRAM_BUILD_LOG, (size_t)loglen, log, NULL);
		}
		clx_ReleaseProgram(p);
		if (err)
			*err = (int)e;
		return NULL;
	}
	if (err)
		*err = 0;
	return (void *)p;
}

static inline void *clx_kernel(void *prog, const unsigned char *name, int *err) {
	cl_int e = 0;
	cl_kernel k = clx_CreateKernel((cl_program)prog, (const char *)name, &e);
	if (err)
		*err = (int)e;
	return (void *)k;
}

static inline void *clx_buffer(void *ctx, unsigned long long size, int flags, int *err) {
	cl_int e = 0;
	cl_mem m = clx_CreateBuffer((cl_context)ctx, (cl_mem_flags)flags, (size_t)size, NULL, &e);
	if (err)
		*err = (int)e;
	return (void *)m;
}

static inline int clx_arg_buffer(void *kernel, int idx, void *buf) {
	return (int)clx_SetKernelArg((cl_kernel)kernel, (cl_uint)idx, sizeof(cl_mem), &buf);
}

static inline int clx_arg_u32(void *kernel, int idx, unsigned int v) {
	cl_uint x = (cl_uint)v;
	return (int)clx_SetKernelArg((cl_kernel)kernel, (cl_uint)idx, sizeof(cl_uint), &x);
}

static inline int clx_write(void *queue, void *buf, void *data, unsigned long long size) {
	return (int)clx_EnqueueWriteBuffer((cl_command_queue)queue, (cl_mem)buf, CLX_TRUE, 0, (size_t)size, data, 0, NULL, NULL);
}

static inline int clx_read(void *queue, void *buf, void *data, unsigned long long size) {
	return (int)clx_EnqueueReadBuffer((cl_command_queue)queue, (cl_mem)buf, CLX_TRUE, 0, (size_t)size, data, 0, NULL, NULL);
}

static inline int clx_ndrange(void *queue, void *kernel, unsigned long long global, unsigned long long local) {
	size_t g = (size_t)global;
	size_t l = (size_t)local;
	return (int)clx_EnqueueNDRangeKernel((cl_command_queue)queue, (cl_kernel)kernel, 1, NULL, &g, &l, 0, NULL, NULL);
}

static inline int clx_finish(void *queue) {
	return (int)clx_Finish((cl_command_queue)queue);
}

static inline void clx_release(void *obj) {
	if (!obj)
		return;
	if (clx_ReleaseMemObject)
		clx_ReleaseMemObject((cl_mem)obj);
}

static inline void clx_release_kernel(void *obj) {
	if (obj && clx_ReleaseKernel)
		clx_ReleaseKernel((cl_kernel)obj);
}

static inline void clx_release_program(void *obj) {
	if (obj && clx_ReleaseProgram)
		clx_ReleaseProgram((cl_program)obj);
}

static inline void clx_release_queue(void *obj) {
	if (obj && clx_ReleaseCommandQueue)
		clx_ReleaseCommandQueue((cl_command_queue)obj);
}

static inline void clx_release_context(void *obj) {
	if (obj && clx_ReleaseContext)
		clx_ReleaseContext((cl_context)obj);
}

#endif // CL_DYN_H
