// Sits between the engine and the phone's Vulkan driver, in GPU TEST and DRIVE TEST only (shim.sh puts it in). When the chip is lost it
// says what the driver was last asked to make and to destroy, and how long ago. Words in files/variant.txt or files/drive.txt:
// vkrobust  the driver checks every buffer access        vknofree  nothing the chip could still read is ever freed
// vkbarrier every barrier waits for everything           vkidle    the engine waits for the chip after every submit
// vkfull    a full barrier before every render pass: the corners of one pass never run beside the pixels of the one before
// vkone     many copies of one mesh are drawn 16 at a time (vkone=<n>: n at a time)
// vkkeep    only pipelines are never destroyed           vkserial  the chip stands still while a pipeline is made
// vknocache the driver keeps no cache of translated shaders and is never asked for one (every start translates them all)
// vkhog=<n> a thread of the app fills n MB and gives them back, again and again: the phone is always short of memory
#include <android/log.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#include <vulkan/vulkan.h>
#define SAY(...) __android_log_print(ANDROID_LOG_INFO, "godot", "GPUTEST shim " __VA_ARGS__)
static int robust, nofree, barrier, idle, keep, serial, one, full, nocache;
static unsigned submits, frees, resets, barriers;
static PFN_vkGetDeviceProcAddr dev_proc;
static PFN_vkCreateDevice create_device;

// What happened last: a ring of the last calls that make or destroy something, and a count of each kind.
#define KINDS 32
static const char *kind[KINDS]; static unsigned many[KINDS]; static double last[KINDS];
static struct { int k; double t; } ring[256]; static unsigned at;
static pthread_mutex_t book = PTHREAD_MUTEX_INITIALIZER, chip = PTHREAD_MUTEX_INITIALIZER;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
static void note(const char *n) {
	pthread_mutex_lock(&book);
	int k = 0;
	while (k < KINDS - 1 && kind[k] && strcmp(kind[k], n)) k++;
	kind[k] = n; many[k]++; last[k] = now(); ring[at % 256].k = k; ring[at++ % 256].t = last[k];
	pthread_mutex_unlock(&book);
}
static VkResult check(VkResult r, const char *where) {
	static int told;
	if (r != VK_ERROR_DEVICE_LOST || told) return r;
	told = 1;
	pthread_mutex_lock(&book);
	double t = now();
	SAY("LOST in %s after %u submits", where, submits);
	for (int k = 0; k < KINDS && kind[k]; k++) SAY("LOST %s: %u, last %.0f ms ago", kind[k], many[k], t - last[k]);
	char b[900]; int n = 0;
	for (unsigned i = at > 60 ? at - 60 : 0; i < at; i++) n += snprintf(b + n, n < 860 ? sizeof b - n : 0, "%d:%.0f ", ring[i % 256].k, t - ring[i % 256].t);
	SAY("LOST the last ones, kind:ms ago: %s", b);
	pthread_mutex_unlock(&book);
	return r;
}

static void *hog(void *mb) { // in the test app only, so that Android closes nothing but what it would for any big app
	const size_t n = (size_t)mb << 20;
	for (unsigned turn = 0;; turn++) {
		unsigned *m = malloc(n);
		if (!m) { SAY("hog: no memory"); return 0; }
		for (size_t i = 0; i < n / 4; i++) m[i] = (unsigned)i * 2654435761u + turn; // not zeros: the phone packs those away for nothing
		if (turn % 20 == 0) SAY("hog turn %u, %zu MB", turn, n >> 20);
		usleep(500000);
		free(m);
	}
}
static void words(void) {
	char b[1024] = {0};
	const char *from[] = {"/data/data/com.example.gputest/files/variant.txt", "/data/data/com.example.drivetest/files/drive.txt"};
	for (int i = 0; i < 2; i++) { FILE *f = fopen(from[i], "r"); if (f) { fread(b, 1, sizeof b - 1, f); fclose(f); } }
	keep = strstr(b, "vkkeep") != 0; serial = strstr(b, "vkserial") != 0; full = strstr(b, "vkfull") != 0;
	const char *w = strstr(b, "vkone"); one = !w ? 0 : w[5] == '=' ? atoi(w + 6) : 16;
	const char *h = strstr(b, "vkhog="); static int hogs; pthread_t who;
	if (h && !hogs++) pthread_create(&who, 0, hog, (void *)(size_t)atoi(h + 6));
	nocache = strstr(b, "vknocache") != 0;
	robust = strstr(b, "vkrobust") != 0; nofree = strstr(b, "vknofree") != 0;
	barrier = strstr(b, "vkbarrier") != 0; idle = strstr(b, "vkidle") != 0;
}
static VKAPI_ATTR VkResult VKAPI_CALL my_create_device(VkPhysicalDevice p, const VkDeviceCreateInfo *ci, const VkAllocationCallbacks *a, VkDevice *d) {
	words();
	VkDeviceCreateInfo c = *ci;
	VkPhysicalDeviceFeatures f;
	int set = 0;
	if (robust && c.pEnabledFeatures) { f = *c.pEnabledFeatures; f.robustBufferAccess = VK_TRUE; c.pEnabledFeatures = &f; set = 1; }
	VkResult r = create_device(p, &c, a, d);
	SAY("device %d, robust %d, nofree %d, barrier %d, idle %d, keep %d, serial %d, one %d, full %d, nocache %d", r, set, nofree, barrier, idle, keep, serial, one, full, nocache);
	return r;
}
// What each command buffer asks the chip to do: its passes and its draws. When the chip is lost, those of the last submits are told, with how
// many command buffers had asked for the very same draw before: what the chip had never drawn until then stands out.
#define DRAWS 1500
#define SEEN 65536
typedef struct { uint64_t pipe, vb, ib; uint32_t count, copies, pass, first; } Draw;
typedef struct { VkCommandBuffer c; Draw now; uint32_t w[24], h[24], passes, draws, others, subs; VkCommandBuffer sub[32]; Draw d[DRAWS]; } Work;
static Work *works[128]; static struct { uint64_t key; uint32_t times; } seen[SEEN];
static VkCommandBuffer sent[8]; static unsigned sent_n;
static Work *work(VkCommandBuffer c) {
	for (int i = 0; i < 128; i++) {
		Work *w = __atomic_load_n(&works[i], __ATOMIC_ACQUIRE);
		if (w && w->c == c) return w;
		if (w) continue;
		pthread_mutex_lock(&book);
		if (!works[i]) { w = calloc(1, sizeof *w); w->c = c; __atomic_store_n(&works[i], w, __ATOMIC_RELEASE); }
		pthread_mutex_unlock(&book);
		if (works[i]->c == c) return works[i];
	}
	return works[127];
}
static uint32_t *times(const Draw *d, int pipe_only) {
	uint64_t k = d->pipe * 0x9E3779B97F4A7C15u;
	if (!pipe_only) k = (((k ^ d->vb) * 0x9E3779B97F4A7C15u ^ d->ib) * 0x9E3779B97F4A7C15u ^ ((uint64_t)d->count << 32 | d->copies)) * 0x9E3779B97F4A7C15u;
	k |= 1;
	for (uint32_t i = k >> 48, n = 0; n < SEEN; n++, i = (i + 1) % SEEN) {
		if (!seen[i].key) seen[i].key = k;
		if (seen[i].key == k) return &seen[i].times;
	}
	return &seen[0].times;
}
static void sizes(VkCommandBuffer c, uint32_t *b) { // draws by how many copies they ask for: 1, to 4, to 16, to 64, to 256, more
	Work *w = work(c);
	for (uint32_t i = 0; i < w->draws && i < DRAWS; i++) { uint32_t k = 0; while (k < 5 && w->d[i].copies > (1u << (2 * k))) k++; b[k]++; if (w->d[i].copies > b[6]) b[6] = w->d[i].copies; }
	for (uint32_t i = 0; i < w->subs && i < 32; i++) sizes(w->sub[i], b);
}
static void sum(VkCommandBuffer c, int tell) {
	Work *w = work(c);
	uint32_t n = w->draws < DRAWS ? w->draws : DRAWS;
	if (!tell) { for (uint32_t i = 0; i < n; i++) { ++*times(&w->d[i], 0); ++*times(&w->d[i], 1); } }
	else {
		SAY("WORK %p: %u passes, %u draws, %u others, %u inner", (void *)c, w->passes, w->draws, w->others, w->subs);
		for (uint32_t p = 0; p <= w->passes && p < 24; p++) {
			uint32_t many_ = 0, copies = 0; uint64_t corners = 0;
			for (uint32_t i = 0; i < n; i++) if (w->d[i].pass == p) { many_++; copies += w->d[i].copies; corners += (uint64_t)w->d[i].count * w->d[i].copies; }
			if (many_) SAY("WORK   pass %u, %ux%u: %u draws, %u copies, %llu corners", p, w->w[p], w->h[p], many_, copies, (unsigned long long)corners);
		}
		for (uint32_t i = 0; i < n; i++) if (w->d[i].count * w->d[i].copies >= 30000)
			SAY("WORK   big in pass %u, draw %u: %u corners x %u = %u", w->d[i].pass, i, w->d[i].count, w->d[i].copies, w->d[i].count * w->d[i].copies);
		for (uint32_t i = 0; i < n; i++) {
			uint32_t t = *times(&w->d[i], 0);
			if (t < 4) SAY("WORK   new in pass %u, draw %u: %u corners x %u from copy %u, mesh %llx, seen %u times, its pipeline %u", w->d[i].pass, i, w->d[i].count, w->d[i].copies, w->d[i].first, (unsigned long long)w->d[i].vb, t, *times(&w->d[i], 1));
		}
	}
	for (uint32_t i = 0; i < w->subs && i < 32; i++) sum(w->sub[i], tell);
}
static PFN_vkCmdPipelineBarrier c_barrier;
static PFN_vkBeginCommandBuffer c_begin; static PFN_vkCmdBeginRenderPass c_pass; static PFN_vkCmdBindPipeline c_pipe; static PFN_vkCmdBindVertexBuffers c_vb; static PFN_vkCmdBindIndexBuffer c_ib;
static PFN_vkCmdDrawIndexed c_drawi; static PFN_vkCmdDraw c_draw; static PFN_vkCmdExecuteCommands c_exec; static PFN_vkCmdDispatch c_disp; static PFN_vkCmdCopyBuffer c_copy;
static VKAPI_ATTR VkResult VKAPI_CALL my_begin(VkCommandBuffer c, const VkCommandBufferBeginInfo *i) { Work *w = work(c); w->passes = w->draws = w->others = w->subs = 0; memset(&w->now, 0, sizeof w->now); return c_begin(c, i); }
static VKAPI_ATTR void VKAPI_CALL my_pass(VkCommandBuffer c, const VkRenderPassBeginInfo *i, VkSubpassContents s) {
	Work *w = work(c);
	w->now.pass = ++w->passes;
	if (w->passes < 24) { w->w[w->passes] = i->renderArea.extent.width; w->h[w->passes] = i->renderArea.extent.height; }
	if (full) {
		const VkMemoryBarrier all = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, 0, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT};
		c_barrier(c, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &all, 0, 0, 0, 0);
	}
	c_pass(c, i, s);
}
static VKAPI_ATTR void VKAPI_CALL my_pipe(VkCommandBuffer c, VkPipelineBindPoint b, VkPipeline p) { if (b == VK_PIPELINE_BIND_POINT_GRAPHICS) work(c)->now.pipe = (uint64_t)p; c_pipe(c, b, p); }
static VKAPI_ATTR void VKAPI_CALL my_vb(VkCommandBuffer c, uint32_t f, uint32_t n, const VkBuffer *b, const VkDeviceSize *o) { if (n) work(c)->now.vb = (uint64_t)b[0] + o[0]; c_vb(c, f, n, b, o); }
static VKAPI_ATTR void VKAPI_CALL my_ib(VkCommandBuffer c, VkBuffer b, VkDeviceSize o, VkIndexType t) { work(c)->now.ib = (uint64_t)b + o; c_ib(c, b, o, t); }
static void put(VkCommandBuffer c, uint32_t count, uint32_t copies, uint32_t first) {
	Work *w = work(c);
	w->now.count = count; w->now.copies = copies; w->now.first = first;
	if (w->draws < DRAWS) w->d[w->draws] = w->now;
	w->draws++;
}
static VKAPI_ATTR void VKAPI_CALL my_drawi(VkCommandBuffer c, uint32_t n, uint32_t m, uint32_t fi, int32_t vo, uint32_t f) {
	put(c, n, m, f);
	if (one && m > (uint32_t)one) for (uint32_t i = 0; i < m; i += one) c_drawi(c, n, m - i < (uint32_t)one ? m - i : (uint32_t)one, fi, vo, f + i);
	else c_drawi(c, n, m, fi, vo, f);
}
static VKAPI_ATTR void VKAPI_CALL my_draw(VkCommandBuffer c, uint32_t n, uint32_t m, uint32_t fv, uint32_t f) { put(c, n, m, f); c_draw(c, n, m, fv, f); }
static VKAPI_ATTR void VKAPI_CALL my_exec(VkCommandBuffer c, uint32_t n, const VkCommandBuffer *s) { Work *w = work(c); for (uint32_t i = 0; i < n; i++) if (w->subs < 32) w->sub[w->subs++] = s[i]; c_exec(c, n, s); }
static VKAPI_ATTR void VKAPI_CALL my_disp(VkCommandBuffer c, uint32_t x, uint32_t y, uint32_t z) { work(c)->others++; c_disp(c, x, y, z); }
static VKAPI_ATTR void VKAPI_CALL my_copy(VkCommandBuffer c, VkBuffer a, VkBuffer b, uint32_t n, const VkBufferCopy *r) { work(c)->others++; c_copy(c, a, b, n, r); }

static VkQueue the_queue;
static PFN_vkQueueSubmit q_submit; static PFN_vkQueueWaitIdle q_idle;
static VKAPI_ATTR VkResult VKAPI_CALL my_submit(VkQueue q, uint32_t n, const VkSubmitInfo *s, VkFence f) {
	pthread_mutex_lock(&chip);
	the_queue = q;
	VkResult r = check(q_submit(q, n, s, f), "submit");
	if (r == VK_SUCCESS && idle) r = check(q_idle(q), "the wait for this very submit");
	static int dead;
	if (r == VK_ERROR_DEVICE_LOST && !dead) { dead = 1; for (unsigned i = sent_n > 4 ? sent_n - 4 : 0; i < sent_n; i++) sum(sent[i % 8], 1); SAY("WORK and this one:"); }
	for (uint32_t i = 0; i < n; i++) for (uint32_t k = 0; k < s[i].commandBufferCount; k++) {
		if (dead) { if (dead++ < 4) sum(s[i].pCommandBuffers[k], 1); continue; }
		if (submits % 900 < 3) {
			uint32_t b[7] = {0};
			sizes(s[i].pCommandBuffers[k], b);
			if (b[0] > 50) { Work *w = work(s[i].pCommandBuffers[k]); uint64_t sum_ = 0, hard = 0; for (uint32_t j = 0; j < w->draws && j < DRAWS; j++) { uint64_t v = (uint64_t)w->d[j].count * w->d[j].copies; sum_ += v; if (v >= 30000) { hard += v; if (submits % 2700 < 3) SAY("heavy: %u corners x %u", w->d[j].count, w->d[j].copies); } } SAY("corners %llu, of them in heavy draws %llu", (unsigned long long)sum_, (unsigned long long)hard); }
			if (b[0]) SAY("draws of 1 copy %u, to 4: %u, to 16: %u, to 64: %u, to 256: %u, more: %u, most %u", b[0], b[1], b[2], b[3], b[4], b[5], b[6]);
		}
		sum(s[i].pCommandBuffers[k], 0); sent[sent_n++ % 8] = s[i].pCommandBuffers[k];
	}
	pthread_mutex_unlock(&chip);
	if (++submits % 600 == 0) SAY("submits %u, frees %u, pool resets %u, barriers %u", submits, frees, resets, barriers);
	return r;
}
static VKAPI_ATTR void VKAPI_CALL my_barrier(VkCommandBuffer c, VkPipelineStageFlags s, VkPipelineStageFlags d, VkDependencyFlags fl, uint32_t nm, const VkMemoryBarrier *m, uint32_t nb, const VkBufferMemoryBarrier *b, uint32_t ni, const VkImageMemoryBarrier *i) {
	barriers++;
	if (barrier) {
		const VkMemoryBarrier all = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, 0, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT};
		c_barrier(c, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &all, nb, b, ni, i);
	} else c_barrier(c, s, d, fl, nm, m, nb, b, ni, i);
}
// Leaks on purpose. Only for test runs of a few minutes.
#define KEEP(N, T) static PFN_##N r_##N; static VKAPI_ATTR void VKAPI_CALL my_##N(VkDevice d, T h, const VkAllocationCallbacks *a) { if (h) { frees++; note(#N); } if (!nofree && !(keep && !strcmp(#N, "vkDestroyPipeline"))) r_##N(d, h, a); }
KEEP(vkFreeMemory, VkDeviceMemory) KEEP(vkDestroyBuffer, VkBuffer) KEEP(vkDestroyImage, VkImage) KEEP(vkDestroyImageView, VkImageView)
KEEP(vkDestroyBufferView, VkBufferView) KEEP(vkDestroyPipeline, VkPipeline) KEEP(vkDestroyFramebuffer, VkFramebuffer) KEEP(vkDestroyRenderPass, VkRenderPass)
KEEP(vkDestroySampler, VkSampler) KEEP(vkDestroyDescriptorPool, VkDescriptorPool) KEEP(vkDestroyPipelineLayout, VkPipelineLayout)
static PFN_vkFreeDescriptorSets f_sets; static PFN_vkResetDescriptorPool r_pool;
static VKAPI_ATTR VkResult VKAPI_CALL my_free_sets(VkDevice d, VkDescriptorPool p, uint32_t n, const VkDescriptorSet *s) { frees += n; note("sets freed"); return nofree ? VK_SUCCESS : f_sets(d, p, n, s); }
#define MAKE(N, INFO, T) static PFN_##N r_##N; static VKAPI_ATTR VkResult VKAPI_CALL my_##N(VkDevice d, const INFO *i, const VkAllocationCallbacks *a, T *o) { note(#N); return check(r_##N(d, i, a, o), #N); }
MAKE(vkAllocateMemory, VkMemoryAllocateInfo, VkDeviceMemory) MAKE(vkCreateBuffer, VkBufferCreateInfo, VkBuffer) MAKE(vkCreateImage, VkImageCreateInfo, VkImage)
MAKE(vkCreateShaderModule, VkShaderModuleCreateInfo, VkShaderModule) MAKE(vkCreateDescriptorPool, VkDescriptorPoolCreateInfo, VkDescriptorPool)
#define PIPES(N, INFO) static PFN_##N r_##N; static VKAPI_ATTR VkResult VKAPI_CALL my_##N(VkDevice d, VkPipelineCache c, uint32_t n, const INFO *i, const VkAllocationCallbacks *a, VkPipeline *o) { \
	if (serial) { pthread_mutex_lock(&chip); if (the_queue) q_idle(the_queue); } \
	VkResult r = r_##N(d, nocache ? VK_NULL_HANDLE : c, n, i, a, o); note(#N); \
	if (serial) pthread_mutex_unlock(&chip); \
	return r; }
PIPES(vkCreateGraphicsPipelines, VkGraphicsPipelineCreateInfo) PIPES(vkCreateComputePipelines, VkComputePipelineCreateInfo)
static PFN_vkAllocateDescriptorSets a_sets; static PFN_vkWaitForFences w_fences; static PFN_vkGetPipelineCacheData g_cache;
static VKAPI_ATTR VkResult VKAPI_CALL my_alloc_sets(VkDevice d, const VkDescriptorSetAllocateInfo *i, VkDescriptorSet *o) { note("sets made"); return a_sets(d, i, o); }
static VKAPI_ATTR VkResult VKAPI_CALL my_wait(VkDevice d, uint32_t n, const VkFence *f, VkBool32 all, uint64_t t) { return check(w_fences(d, n, f, all, t), "wait"); }
static VKAPI_ATTR VkResult VKAPI_CALL my_cache(VkDevice d, VkPipelineCache c, size_t *n, void *o) {
	if (nocache) { if (!o) *n = 64; else memset(o, 0, *n); return VK_SUCCESS; } // never grows: the engine keeps its file as it is
	note("cache read"); return g_cache(d, c, n, o);
}
static VKAPI_ATTR VkResult VKAPI_CALL my_reset_pool(VkDevice d, VkDescriptorPool p, VkDescriptorPoolResetFlags f) { resets++; return r_pool(d, p, f); }

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL my_dev_proc(VkDevice d, const char *n);
// The engine asks for the device's calls by way of the instance, not of the device: until 2027-01-01 none of them went through here
// but vkCreateDevice, and December's vkidle, vkbarrier and vknofree changed nothing.
static PFN_vkVoidFunction take(const char *n, PFN_vkVoidFunction r) {
#define TAKE(N, V, M) if (!strcmp(n, #N)) { V = (PFN_##N)r; return (PFN_vkVoidFunction)M; }
#define TAKE_KEEP(N) TAKE(N, r_##N, my_##N)
	if (!strcmp(n, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)my_dev_proc;
	TAKE(vkQueueSubmit, q_submit, my_submit) TAKE(vkCmdPipelineBarrier, c_barrier, my_barrier)
	TAKE(vkFreeDescriptorSets, f_sets, my_free_sets) TAKE(vkResetDescriptorPool, r_pool, my_reset_pool)
	TAKE_KEEP(vkFreeMemory) TAKE_KEEP(vkDestroyBuffer) TAKE_KEEP(vkDestroyImage) TAKE_KEEP(vkDestroyImageView) TAKE_KEEP(vkDestroyBufferView) TAKE_KEEP(vkDestroyPipeline)
	TAKE_KEEP(vkAllocateMemory) TAKE_KEEP(vkCreateBuffer) TAKE_KEEP(vkCreateImage) TAKE_KEEP(vkCreateShaderModule) TAKE_KEEP(vkCreateDescriptorPool)
	TAKE(vkBeginCommandBuffer, c_begin, my_begin) TAKE(vkCmdBeginRenderPass, c_pass, my_pass) TAKE(vkCmdBindPipeline, c_pipe, my_pipe) TAKE(vkCmdBindVertexBuffers, c_vb, my_vb)
	TAKE(vkCmdBindIndexBuffer, c_ib, my_ib) TAKE(vkCmdDrawIndexed, c_drawi, my_drawi) TAKE(vkCmdDraw, c_draw, my_draw) TAKE(vkCmdExecuteCommands, c_exec, my_exec)
	TAKE(vkCmdDispatch, c_disp, my_disp) TAKE(vkCmdCopyBuffer, c_copy, my_copy)
	TAKE_KEEP(vkCreateGraphicsPipelines) TAKE_KEEP(vkCreateComputePipelines)
	TAKE(vkAllocateDescriptorSets, a_sets, my_alloc_sets) TAKE(vkWaitForFences, w_fences, my_wait) TAKE(vkGetPipelineCacheData, g_cache, my_cache)
	TAKE_KEEP(vkDestroyFramebuffer) TAKE_KEEP(vkDestroyRenderPass) TAKE_KEEP(vkDestroySampler) TAKE_KEEP(vkDestroyDescriptorPool) TAKE_KEEP(vkDestroyPipelineLayout)
	return r;
}
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL my_dev_proc(VkDevice d, const char *n) { PFN_vkVoidFunction r = dev_proc(d, n); return r ? take(n, r) : r; }
// Hides libvulkan's own; every other name is found in libvulkan.so behind this library.
__attribute__((visibility("default"))) PFN_vkVoidFunction shim_proc(VkInstance i, const char *n) __asm__("vkGetInstanceProcAddr");
PFN_vkVoidFunction shim_proc(VkInstance i, const char *n) {
	extern void *dlopen(const char *, int); extern void *dlsym(void *, const char *);
	static PFN_vkGetInstanceProcAddr real;
	if (!real) {
		void *lib = dlopen("libvulkan.so", 2);
		q_idle = (PFN_vkQueueWaitIdle)dlsym(lib, "vkQueueWaitIdle");
		real = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
	}
	PFN_vkVoidFunction r = real(i, n);
	if (!r) return r;
	if (!strcmp(n, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction)shim_proc;
	if (!strcmp(n, "vkGetDeviceProcAddr")) { dev_proc = (PFN_vkGetDeviceProcAddr)r; return (PFN_vkVoidFunction)my_dev_proc; }
	if (!strcmp(n, "vkCreateDevice")) { create_device = (PFN_vkCreateDevice)r; return (PFN_vkVoidFunction)my_create_device; }
	return take(n, r);
}
