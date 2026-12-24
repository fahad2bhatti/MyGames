// Sits between the engine and the phone's Vulkan driver, in GPU TEST only (shim.sh puts it in). Words in files/variant.txt:
// vkrobust  the driver checks every buffer access        vknofree  nothing the chip could still read is ever freed
// vkbarrier every barrier waits for everything           vkidle    the engine waits for the chip after every submit
#include <android/log.h>
#include <stdio.h>
#include <string.h>
#include <vulkan/vulkan.h>
#define SAY(...) __android_log_print(ANDROID_LOG_INFO, "godot", "GPUTEST shim " __VA_ARGS__)
static int robust, nofree, barrier, idle;
static unsigned submits, frees, resets, barriers;
static PFN_vkGetDeviceProcAddr dev_proc;
static PFN_vkCreateDevice create_device;

static void words(void) {
	char b[512] = {0};
	FILE *f = fopen("/data/data/com.example.gputest/files/variant.txt", "r");
	if (f) { fread(b, 1, sizeof b - 1, f); fclose(f); }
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
	SAY("device %d, robust %d, nofree %d, barrier %d, idle %d", r, set, nofree, barrier, idle);
	return r;
}
static PFN_vkQueueSubmit q_submit; static PFN_vkQueueWaitIdle q_idle;
static VKAPI_ATTR VkResult VKAPI_CALL my_submit(VkQueue q, uint32_t n, const VkSubmitInfo *s, VkFence f) {
	VkResult r = q_submit(q, n, s, f);
	if (idle) q_idle(q);
	if (++submits % 600 == 0) SAY("submits %u, frees %u, pool resets %u, barriers %u", submits, frees, resets, barriers);
	return r;
}
static PFN_vkCmdPipelineBarrier c_barrier;
static VKAPI_ATTR void VKAPI_CALL my_barrier(VkCommandBuffer c, VkPipelineStageFlags s, VkPipelineStageFlags d, VkDependencyFlags fl, uint32_t nm, const VkMemoryBarrier *m, uint32_t nb, const VkBufferMemoryBarrier *b, uint32_t ni, const VkImageMemoryBarrier *i) {
	barriers++;
	if (barrier) {
		const VkMemoryBarrier all = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, 0, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT, VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT};
		c_barrier(c, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &all, nb, b, ni, i);
	} else c_barrier(c, s, d, fl, nm, m, nb, b, ni, i);
}
// Leaks on purpose. Only for test runs of a few minutes.
#define KEEP(N, T) static PFN_##N r_##N; static VKAPI_ATTR void VKAPI_CALL my_##N(VkDevice d, T h, const VkAllocationCallbacks *a) { if (h) frees++; if (!nofree) r_##N(d, h, a); }
KEEP(vkFreeMemory, VkDeviceMemory) KEEP(vkDestroyBuffer, VkBuffer) KEEP(vkDestroyImage, VkImage) KEEP(vkDestroyImageView, VkImageView)
KEEP(vkDestroyBufferView, VkBufferView) KEEP(vkDestroyPipeline, VkPipeline) KEEP(vkDestroyFramebuffer, VkFramebuffer) KEEP(vkDestroyRenderPass, VkRenderPass)
KEEP(vkDestroySampler, VkSampler) KEEP(vkDestroyDescriptorPool, VkDescriptorPool) KEEP(vkDestroyPipelineLayout, VkPipelineLayout)
static PFN_vkFreeDescriptorSets f_sets; static PFN_vkResetDescriptorPool r_pool;
static VKAPI_ATTR VkResult VKAPI_CALL my_free_sets(VkDevice d, VkDescriptorPool p, uint32_t n, const VkDescriptorSet *s) { frees += n; return nofree ? VK_SUCCESS : f_sets(d, p, n, s); }
static VKAPI_ATTR VkResult VKAPI_CALL my_reset_pool(VkDevice d, VkDescriptorPool p, VkDescriptorPoolResetFlags f) { resets++; return r_pool(d, p, f); }

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL my_dev_proc(VkDevice d, const char *n) {
	PFN_vkVoidFunction r = dev_proc(d, n);
	if (!r) return r;
#define TAKE(N, V, M) if (!strcmp(n, #N)) { V = (PFN_##N)r; return (PFN_vkVoidFunction)M; }
#define TAKE_KEEP(N) TAKE(N, r_##N, my_##N)
	if (!strcmp(n, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)my_dev_proc;
	if (!strcmp(n, "vkQueueSubmit")) q_idle = (PFN_vkQueueWaitIdle)dev_proc(d, "vkQueueWaitIdle");
	TAKE(vkQueueSubmit, q_submit, my_submit) TAKE(vkCmdPipelineBarrier, c_barrier, my_barrier)
	TAKE(vkFreeDescriptorSets, f_sets, my_free_sets) TAKE(vkResetDescriptorPool, r_pool, my_reset_pool)
	TAKE_KEEP(vkFreeMemory) TAKE_KEEP(vkDestroyBuffer) TAKE_KEEP(vkDestroyImage) TAKE_KEEP(vkDestroyImageView) TAKE_KEEP(vkDestroyBufferView) TAKE_KEEP(vkDestroyPipeline)
	TAKE_KEEP(vkDestroyFramebuffer) TAKE_KEEP(vkDestroyRenderPass) TAKE_KEEP(vkDestroySampler) TAKE_KEEP(vkDestroyDescriptorPool) TAKE_KEEP(vkDestroyPipelineLayout)
	return r;
}
// Hides libvulkan's own; every other name is found in libvulkan.so behind this library.
__attribute__((visibility("default"))) PFN_vkVoidFunction shim_proc(VkInstance i, const char *n) __asm__("vkGetInstanceProcAddr");
PFN_vkVoidFunction shim_proc(VkInstance i, const char *n) {
	extern void *dlopen(const char *, int); extern void *dlsym(void *, const char *);
	static PFN_vkGetInstanceProcAddr real;
	if (!real) real = (PFN_vkGetInstanceProcAddr)dlsym(dlopen("libvulkan.so", 2), "vkGetInstanceProcAddr");
	PFN_vkVoidFunction r = real(i, n);
	if (!r) return r;
	if (!strcmp(n, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction)shim_proc;
	if (!strcmp(n, "vkGetDeviceProcAddr")) { dev_proc = (PFN_vkGetDeviceProcAddr)r; return (PFN_vkVoidFunction)my_dev_proc; }
	if (!strcmp(n, "vkCreateDevice")) { create_device = (PFN_vkCreateDevice)r; return (PFN_vkVoidFunction)my_create_device; }
	return r;
}
