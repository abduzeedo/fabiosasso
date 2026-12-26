#define VK_USE_PLATFORM_ANDROID_KHR
#include <algorithm>
#include <android/asset_manager_jni.h>
#include <android/imagedecoder.h>
#include <android/log.h>
#include <android/native_window_jni.h>
#include <array>
#include <functional>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
#include <vulkan/vulkan.h>

namespace {
using namespace std;
#define CHECK(call)                                                                                          \
    do {                                                                                                     \
        VkResult result = (call);                                                                            \
        if (result < 0)                                                                                      \
            throw runtime_error(string(#call) + ": " + to_string(result));                                   \
    } while (0)
constexpr auto stages = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT;
constexpr VkFormat rgba = VK_FORMAT_R8G8B8A8_UNORM;

struct Buffer {
    VkBuffer handle{};
    VkDeviceMemory memory{};
};
struct Image {
    VkImage handle{};
    VkDeviceMemory memory{};
    VkImageView view{};
};
struct Target {
    VkFramebuffer framebuffer{};
    VkSemaphore finished{};
};
struct Draw {
    float placement[4], angles[4], size[4], material[4];
};
struct Letter {
    Draw push;
    float first, count;
};

class Renderer {
    vector<function<void()>> cleanup;
    AAssetManager *assets{};
    VkInstance instance{};
    VkSurfaceKHR surface{};
    VkPhysicalDevice gpu{};
    VkDevice device{};
    VkQueue queue{};
    VkCommandBuffer cmd{};
    VkFence fence{};
    VkSemaphore acquired{};
    VkSwapchainKHR swapchain{};
    VkExtent2D extent{};
    VkFormat format{};
    VkSampleCountFlagBits samples = VK_SAMPLE_COUNT_1_BIT;
    VkRenderPass pass{};
    VkPipelineLayout layout{};
    VkPipeline letters{}, shadows{};
    VkDescriptorSet textures{};
    vector<Target> targets;
    Buffer mesh[3], indices[3];

    vector<uint8_t> read(const string &path) {
        unique_ptr<AAsset, decltype(&AAsset_close)> file(
            AAssetManager_open(assets, path.c_str(), AASSET_MODE_BUFFER), AAsset_close);
        if (!file)
            throw runtime_error("Missing " + path);
        vector<uint8_t> bytes(AAsset_getLength(file.get()));
        if (AAsset_read(file.get(), bytes.data(), bytes.size()) != int(bytes.size()))
            throw runtime_error("Cannot read " + path);
        return bytes;
    }

    VkDeviceMemory allocate(VkMemoryRequirements req, VkMemoryPropertyFlags flags) {
        VkPhysicalDeviceMemoryProperties props;
        vkGetPhysicalDeviceMemoryProperties(gpu, &props);
        for (uint32_t i = 0; i < props.memoryTypeCount; ++i) {
            if ((req.memoryTypeBits & (1u << i)) && (props.memoryTypes[i].propertyFlags & flags) == flags) {
                VkMemoryAllocateInfo info{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
                info.allocationSize = req.size;
                info.memoryTypeIndex = i;
                VkDeviceMemory memory;
                CHECK(vkAllocateMemory(device, &info, nullptr, &memory));
                return memory;
            }
        }
        throw runtime_error("No compatible Vulkan memory type");
    }

    Buffer buffer(const vector<uint8_t> &data, VkBufferUsageFlags usage) {
        Buffer b;
        VkBufferCreateInfo info{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
        info.size = data.size();
        info.usage = usage;
        CHECK(vkCreateBuffer(device, &info, nullptr, &b.handle));
        VkMemoryRequirements req;
        vkGetBufferMemoryRequirements(device, b.handle, &req);
        b.memory = allocate(req, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        cleanup.push_back([=] {
            vkDestroyBuffer(device, b.handle, nullptr);
            vkFreeMemory(device, b.memory, nullptr);
        });
        CHECK(vkBindBufferMemory(device, b.handle, b.memory, 0));
        void *dst;
        CHECK(vkMapMemory(device, b.memory, 0, data.size(), 0, &dst));
        memcpy(dst, data.data(), data.size());
        vkUnmapMemory(device, b.memory);
        return b;
    }

    VkImageView view(VkImage image, VkFormat fmt, VkImageAspectFlags aspect) {
        VkImageViewCreateInfo info{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
        info.image = image;
        info.viewType = VK_IMAGE_VIEW_TYPE_2D;
        info.format = fmt;
        info.subresourceRange = {aspect, 0, 1, 0, 1};
        VkImageView v;
        CHECK(vkCreateImageView(device, &info, nullptr, &v));
        cleanup.push_back([=] { vkDestroyImageView(device, v, nullptr); });
        return v;
    }

    Image image(VkExtent2D size, VkFormat fmt, VkImageUsageFlags usage, VkSampleCountFlagBits count) {
        Image img;
        VkImageCreateInfo info{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
        info.imageType = VK_IMAGE_TYPE_2D;
        info.format = fmt;
        info.extent = {size.width, size.height, 1};
        info.mipLevels = 1;
        info.arrayLayers = 1;
        info.samples = count;
        info.usage = usage;
        CHECK(vkCreateImage(device, &info, nullptr, &img.handle));
        VkMemoryRequirements req;
        vkGetImageMemoryRequirements(device, img.handle, &req);
        img.memory = allocate(req, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        cleanup.push_back([=] {
            vkDestroyImage(device, img.handle, nullptr);
            vkFreeMemory(device, img.memory, nullptr);
        });
        CHECK(vkBindImageMemory(device, img.handle, img.memory, 0));
        img.view = view(img.handle, fmt,
                        usage & VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT ? VK_IMAGE_ASPECT_DEPTH_BIT
                                                                            : VK_IMAGE_ASPECT_COLOR_BIT);
        return img;
    }

    VkImageView texture(string name) {
        auto data = read(name);
        VkExtent2D size{384, 384};
        if (name.find(".png") != string::npos) {
            AImageDecoder *raw = nullptr;
            if (AImageDecoder_createFromBuffer(data.data(), data.size(), &raw) !=
                ANDROID_IMAGE_DECODER_SUCCESS)
                throw runtime_error(name);
            unique_ptr<AImageDecoder, decltype(&AImageDecoder_delete)> decoder(raw, AImageDecoder_delete);
            auto header = AImageDecoder_getHeaderInfo(raw);
            size.width = AImageDecoderHeaderInfo_getWidth(header);
            size.height = AImageDecoderHeaderInfo_getHeight(header);
            AImageDecoder_setAndroidBitmapFormat(raw, ANDROID_BITMAP_FORMAT_RGBA_8888);
            vector<uint8_t> pixels(size.width * size.height * 4);
            if (AImageDecoder_decodeImage(raw, pixels.data(), size.width * 4, pixels.size()) !=
                ANDROID_IMAGE_DECODER_SUCCESS)
                throw runtime_error("Cannot decode " + name);
            data.swap(pixels);
        }
        auto img = image(size, rgba, VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT,
                         VK_SAMPLE_COUNT_1_BIT);
        auto staging = buffer(data, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
        VkImageMemoryBarrier barrier{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
        barrier.srcQueueFamilyIndex = barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        barrier.image = img.handle;
        barrier.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
        barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0,
                             nullptr, 0, nullptr, 1, &barrier);
        VkBufferImageCopy copy{};
        copy.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
        copy.imageExtent = {size.width, size.height, 1};
        vkCmdCopyBufferToImage(cmd, staging.handle, img.handle, barrier.newLayout, 1, &copy);
        barrier.oldLayout = barrier.newLayout;
        barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0,
                             nullptr, 0, nullptr, 1, &barrier);
        CHECK(vkEndCommandBuffer(cmd));
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.commandBufferCount = 1;
        submit.pCommandBuffers = &cmd;
        CHECK(vkQueueSubmit(queue, 1, &submit, VK_NULL_HANDLE));
        CHECK(vkQueueWaitIdle(queue));
        // Staging buffer is the most recent allocation.
        cleanup.back()();
        cleanup.pop_back();
        return img.view;
    }

    void loadAssets() {
        int i = 0;
        for (string name : {"gloss", "relief", "punch"}) {
            mesh[i] = buffer(read(name + ".mesh"), VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
            indices[i] = buffer(read(name + ".indices"), VK_BUFFER_USAGE_INDEX_BUFFER_BIT);
            ++i;
        }
        VkSamplerCreateInfo samplerInfo{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
        samplerInfo.magFilter = samplerInfo.minFilter = VK_FILTER_LINEAR;
        samplerInfo.addressModeU = samplerInfo.addressModeV = samplerInfo.addressModeW =
            VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        VkSampler sampler;
        CHECK(vkCreateSampler(device, &samplerInfo, nullptr, &sampler));
        cleanup.push_back([=] { vkDestroySampler(device, sampler, nullptr); });
        constexpr auto type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        VkDescriptorSetLayoutBinding bindings[5]{};
        VkDescriptorImageInfo images[5]{};
        uint32_t n = 0;
        for (auto name : {"black.rgba", "orange.rgba", "normals.png", "shadows.png", "relief-shadows.png"}) {
            VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
            CHECK(vkBeginCommandBuffer(cmd, &begin));
            images[n] = {sampler, texture(name), VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
            bindings[n] = {n, type, 1, VK_SHADER_STAGE_FRAGMENT_BIT, nullptr};
            n++;
        }
        VkDescriptorSetLayoutCreateInfo desc{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
        desc.bindingCount = 5;
        desc.pBindings = bindings;
        VkDescriptorSetLayout setLayout;
        CHECK(vkCreateDescriptorSetLayout(device, &desc, nullptr, &setLayout));
        cleanup.push_back([=] { vkDestroyDescriptorSetLayout(device, setLayout, nullptr); });
        VkDescriptorPoolSize poolSize{type, 5};
        VkDescriptorPoolCreateInfo poolInfo{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
        poolInfo.maxSets = 1;
        poolInfo.poolSizeCount = 1;
        poolInfo.pPoolSizes = &poolSize;
        VkDescriptorPool pool;
        CHECK(vkCreateDescriptorPool(device, &poolInfo, nullptr, &pool));
        cleanup.push_back([=] { vkDestroyDescriptorPool(device, pool, nullptr); });
        VkDescriptorSetAllocateInfo alloc{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
        alloc.descriptorPool = pool;
        alloc.descriptorSetCount = 1;
        alloc.pSetLayouts = &setLayout;
        CHECK(vkAllocateDescriptorSets(device, &alloc, &textures));
        for (uint32_t j = 0; j < 5; j++) {
            VkWriteDescriptorSet write{VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET};
            write.dstSet = textures;
            write.dstBinding = j;
            write.descriptorCount = 1;
            write.descriptorType = type;
            write.pImageInfo = &images[j];
            vkUpdateDescriptorSets(device, 1, &write, 0, nullptr);
        }
        VkPushConstantRange range{stages, 0, sizeof(Draw)};
        VkPipelineLayoutCreateInfo info{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
        info.setLayoutCount = 1;
        info.pSetLayouts = &setLayout;
        info.pushConstantRangeCount = 1;
        info.pPushConstantRanges = &range;
        CHECK(vkCreatePipelineLayout(device, &info, nullptr, &layout));
        cleanup.push_back([=] { vkDestroyPipelineLayout(device, layout, nullptr); });
    }

    VkSemaphore semaphore() {
        VkSemaphoreCreateInfo info{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
        VkSemaphore sem;
        CHECK(vkCreateSemaphore(device, &info, nullptr, &sem));
        cleanup.push_back([=] { vkDestroySemaphore(device, sem, nullptr); });
        return sem;
    }

    void makeTargets(ANativeWindow *window) {
        VkSurfaceCapabilitiesKHR caps;
        CHECK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu, surface, &caps));
        uint32_t count = 0;
        CHECK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &count, nullptr));
        vector<VkSurfaceFormatKHR> formats(count);
        CHECK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu, surface, &count, formats.data()));
        for (auto f : formats)
            if (f.format == rgba || f.format == VK_FORMAT_B8G8R8A8_UNORM) {
                format = f.format;
                break;
            }
        if (!format)
            throw runtime_error("No RGBA swapchain");
        extent = caps.currentExtent;
        if (extent.width == UINT32_MAX)
            extent = {uint32_t(ANativeWindow_getWidth(window)), uint32_t(ANativeWindow_getHeight(window))};
        VkSwapchainCreateInfoKHR info{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
        info.surface = surface;
        info.minImageCount = max(3u, caps.minImageCount);
        if (caps.maxImageCount)
            info.minImageCount = min(info.minImageCount, caps.maxImageCount);
        info.imageFormat = format;
        info.imageColorSpace = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
        info.imageExtent = extent;
        info.imageArrayLayers = 1;
        info.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        info.preTransform = caps.currentTransform;
        info.compositeAlpha = (caps.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR)
                                  ? VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR
                                  : VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR;
        info.presentMode = VK_PRESENT_MODE_FIFO_KHR;
        info.clipped = VK_TRUE;
        CHECK(vkCreateSwapchainKHR(device, &info, nullptr, &swapchain));
        cleanup.push_back([=] { vkDestroySwapchainKHR(device, swapchain, nullptr); });
        CHECK(vkGetSwapchainImagesKHR(device, swapchain, &count, nullptr));
        vector<VkImage> images(count);
        CHECK(vkGetSwapchainImagesKHR(device, swapchain, &count, images.data()));
        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(gpu, &props);
        auto mask = props.limits.framebufferColorSampleCounts & props.limits.framebufferDepthSampleCounts;
        if (mask & VK_SAMPLE_COUNT_2_BIT)
            samples = VK_SAMPLE_COUNT_2_BIT;
        else if (mask & VK_SAMPLE_COUNT_4_BIT)
            samples = VK_SAMPLE_COUNT_4_BIT;
        __android_log_print(ANDROID_LOG_INFO, "Lettrix", "Vulkan %s %ux%u %dx", props.deviceName,
                            extent.width, extent.height, int(samples));
        bool ms = samples != VK_SAMPLE_COUNT_1_BIT;
        constexpr auto depthFormat = VK_FORMAT_D16_UNORM;
        VkAttachmentDescription attachments[3]{};
        attachments[0] = {0,
                          format,
                          samples,
                          VK_ATTACHMENT_LOAD_OP_CLEAR,
                          ms ? VK_ATTACHMENT_STORE_OP_DONT_CARE : VK_ATTACHMENT_STORE_OP_STORE,
                          VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                          VK_ATTACHMENT_STORE_OP_DONT_CARE,
                          VK_IMAGE_LAYOUT_UNDEFINED,
                          ms ? VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : VK_IMAGE_LAYOUT_PRESENT_SRC_KHR};
        attachments[1] = {0,
                          depthFormat,
                          samples,
                          VK_ATTACHMENT_LOAD_OP_CLEAR,
                          VK_ATTACHMENT_STORE_OP_DONT_CARE,
                          VK_ATTACHMENT_LOAD_OP_DONT_CARE,
                          VK_ATTACHMENT_STORE_OP_DONT_CARE,
                          VK_IMAGE_LAYOUT_UNDEFINED,
                          VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL};
        attachments[2] = attachments[0];
        attachments[2].samples = VK_SAMPLE_COUNT_1_BIT;
        attachments[2].loadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        attachments[2].storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        attachments[2].finalLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
        VkAttachmentReference color{0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL},
            depth{1, VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL},
            resolve{2, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
        VkSubpassDescription sub{};
        sub.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
        sub.colorAttachmentCount = 1;
        sub.pColorAttachments = &color;
        sub.pDepthStencilAttachment = &depth;
        sub.pResolveAttachments = ms ? &resolve : nullptr;
        VkRenderPassCreateInfo rp{VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO};
        rp.attachmentCount = ms ? 3 : 2;
        rp.pAttachments = attachments;
        rp.subpassCount = 1;
        rp.pSubpasses = &sub;
        CHECK(vkCreateRenderPass(device, &rp, nullptr, &pass));
        cleanup.push_back([=] { vkDestroyRenderPass(device, pass, nullptr); });
        auto depthView =
            image(extent, depthFormat, VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT, samples).view;
        VkImageView colorView =
            ms ? image(extent, format, VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT, samples).view : VK_NULL_HANDLE;
        for (auto handle : images) {
            auto v = view(handle, format, VK_IMAGE_ASPECT_COLOR_BIT);
            VkImageView views[] = {ms ? colorView : v, depthView, v};
            VkFramebufferCreateInfo fb{VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO};
            fb.renderPass = pass;
            fb.attachmentCount = rp.attachmentCount;
            fb.pAttachments = views;
            fb.width = extent.width;
            fb.height = extent.height;
            fb.layers = 1;
            Target target;
            CHECK(vkCreateFramebuffer(device, &fb, nullptr, &target.framebuffer));
            cleanup.push_back([=] { vkDestroyFramebuffer(device, target.framebuffer, nullptr); });
            target.finished = semaphore();
            targets.push_back(target);
        }
    }
    VkPipelineShaderStageCreateInfo shader(string file, VkShaderStageFlagBits stage) {
        auto bytes = read(file);
        VkShaderModuleCreateInfo info{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        info.codeSize = bytes.size();
        info.pCode = reinterpret_cast<const uint32_t *>(bytes.data());
        VkShaderModule module;
        CHECK(vkCreateShaderModule(device, &info, nullptr, &module));
        cleanup.push_back([=] { vkDestroyShaderModule(device, module, nullptr); });
        return {
            VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0, stage, module, "main", nullptr};
    }

    void pipelines() {
        VkPipelineShaderStageCreateInfo shaders[] = {shader("letter.vert.spv", VK_SHADER_STAGE_VERTEX_BIT),
                                                     shader("letter.frag.spv", VK_SHADER_STAGE_FRAGMENT_BIT)};
        VkVertexInputBindingDescription binding{0, 32, VK_VERTEX_INPUT_RATE_VERTEX};
        VkVertexInputAttributeDescription attrs[] = {{0, 0, VK_FORMAT_R32G32B32_SFLOAT, 0},
                                                     {1, 0, VK_FORMAT_R32G32B32_SFLOAT, 12},
                                                     {2, 0, VK_FORMAT_R32G32_SFLOAT, 24}};
        VkPipelineVertexInputStateCreateInfo vertex{
            VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
        vertex.vertexBindingDescriptionCount = 1;
        vertex.pVertexBindingDescriptions = &binding;
        vertex.vertexAttributeDescriptionCount = 3;
        vertex.pVertexAttributeDescriptions = attrs;
        VkPipelineInputAssemblyStateCreateInfo assembly{
            VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
        VkViewport viewport{0, 0, float(extent.width), float(extent.height), 0, 1};
        VkRect2D scissor{{0, 0}, extent};
        VkPipelineViewportStateCreateInfo vp{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
        vp.viewportCount = vp.scissorCount = 1;
        vp.pViewports = &viewport;
        vp.pScissors = &scissor;
        VkPipelineRasterizationStateCreateInfo raster{
            VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
        raster.lineWidth = 1;
        VkPipelineMultisampleStateCreateInfo aa{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
        aa.rasterizationSamples = samples;
        VkPipelineDepthStencilStateCreateInfo depth{
            VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
        depth.depthCompareOp = VK_COMPARE_OP_LESS_OR_EQUAL;
        VkPipelineColorBlendAttachmentState blend{};
        blend.colorWriteMask = 15;
        blend.blendEnable = true;
        blend.srcColorBlendFactor = blend.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
        blend.dstColorBlendFactor = blend.dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        VkPipelineColorBlendStateCreateInfo color{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
        color.attachmentCount = 1;
        color.pAttachments = &blend;
        VkGraphicsPipelineCreateInfo info{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO};
        info.layout = layout;
        info.renderPass = pass;
        info.stageCount = 2;
        info.pStages = shaders;
        info.pVertexInputState = &vertex;
        info.pInputAssemblyState = &assembly;
        info.pViewportState = &vp;
        info.pRasterizationState = &raster;
        info.pMultisampleState = &aa;
        info.pDepthStencilState = &depth;
        info.pColorBlendState = &color;
        assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP;
        CHECK(vkCreateGraphicsPipelines(device, VK_NULL_HANDLE, 1, &info, nullptr, &shadows));
        cleanup.push_back([=] { vkDestroyPipeline(device, shadows, nullptr); });
        assembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
        depth.depthTestEnable = depth.depthWriteEnable = true;
        CHECK(vkCreateGraphicsPipelines(device, VK_NULL_HANDLE, 1, &info, nullptr, &letters));
        cleanup.push_back([=] { vkDestroyPipeline(device, letters, nullptr); });
    }

  public:
    ~Renderer() {
        if (device)
            vkDeviceWaitIdle(device);
        for (auto i = cleanup.rbegin(); i != cleanup.rend(); ++i)
            (*i)();
    }
    void init(ANativeWindow *window, AAssetManager *manager) {
        assets = manager;
        cleanup.push_back([=] { ANativeWindow_release(window); });
        const char *extensions[] = {VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_ANDROID_SURFACE_EXTENSION_NAME};
        VkInstanceCreateInfo info{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
        app.pApplicationName = "Lettrix";
        app.apiVersion = VK_API_VERSION_1_0;
        info.pApplicationInfo = &app;
        info.enabledExtensionCount = 2;
        info.ppEnabledExtensionNames = extensions;
        CHECK(vkCreateInstance(&info, nullptr, &instance));
        cleanup.push_back([=] { vkDestroyInstance(instance, nullptr); });
        VkAndroidSurfaceCreateInfoKHR si{VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR};
        si.window = window;
        CHECK(vkCreateAndroidSurfaceKHR(instance, &si, nullptr, &surface));
        cleanup.push_back([=] { vkDestroySurfaceKHR(instance, surface, nullptr); });
        uint32_t count = 0;
        CHECK(vkEnumeratePhysicalDevices(instance, &count, nullptr));
        if (!count)
            throw runtime_error("Vulkan unavailable");
        vector<VkPhysicalDevice> devices(count);
        CHECK(vkEnumeratePhysicalDevices(instance, &count, devices.data()));
        gpu = devices.front();
        vkGetPhysicalDeviceQueueFamilyProperties(gpu, &count, nullptr);
        vector<VkQueueFamilyProperties> props(count);
        vkGetPhysicalDeviceQueueFamilyProperties(gpu, &count, props.data());
        uint32_t q = 0;
        for (; q < count; q++) {
            VkBool32 present;
            CHECK(vkGetPhysicalDeviceSurfaceSupportKHR(gpu, q, surface, &present));
            if (present && (props[q].queueFlags & VK_QUEUE_GRAPHICS_BIT))
                break;
        }
        if (q == count)
            throw runtime_error("No graphics queue");
        float priority = 1;
        VkDeviceQueueCreateInfo qi{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
        qi.queueFamilyIndex = q;
        qi.queueCount = 1;
        qi.pQueuePriorities = &priority;
        const char *swap = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
        VkDeviceCreateInfo di{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
        di.queueCreateInfoCount = 1;
        di.pQueueCreateInfos = &qi;
        di.enabledExtensionCount = 1;
        di.ppEnabledExtensionNames = &swap;
        CHECK(vkCreateDevice(gpu, &di, nullptr, &device));
        cleanup.push_back([=] { vkDestroyDevice(device, nullptr); });
        vkGetDeviceQueue(device, q, 0, &queue);
        VkCommandPoolCreateInfo pi{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
        pi.queueFamilyIndex = q;
        pi.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
        VkCommandPool pool;
        CHECK(vkCreateCommandPool(device, &pi, nullptr, &pool));
        cleanup.push_back([=] { vkDestroyCommandPool(device, pool, nullptr); });
        VkCommandBufferAllocateInfo alloc{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
        alloc.commandPool = pool;
        alloc.commandBufferCount = 1;
        CHECK(vkAllocateCommandBuffers(device, &alloc, &cmd));
        VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
        fi.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        CHECK(vkCreateFence(device, &fi, nullptr, &fence));
        cleanup.push_back([=] { vkDestroyFence(device, fence, nullptr); });
        acquired = semaphore();
        loadAssets();
        makeTargets(window);
        pipelines();
    }

    bool draw(int poster, Letter *data, int count) {
        // Shared depth/MSAA attachments and command buffer are fenced together.
        CHECK(vkWaitForFences(device, 1, &fence, VK_TRUE, UINT64_MAX));
        uint32_t idx;
        auto status = vkAcquireNextImageKHR(device, swapchain, 100000000, acquired, VK_NULL_HANDLE, &idx);
        if (status == VK_TIMEOUT)
            return true;
        if (status == VK_ERROR_OUT_OF_DATE_KHR)
            return false;
        CHECK(status);
        auto target = targets.at(idx);
        VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        CHECK(vkBeginCommandBuffer(cmd, &begin));
        VkClearValue clear[2]{};
        clear[1].depthStencil.depth = 1;
        VkRenderPassBeginInfo render{VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO};
        render.renderPass = pass;
        render.framebuffer = target.framebuffer;
        render.renderArea.extent = extent;
        render.clearValueCount = 2;
        render.pClearValues = clear;
        vkCmdBeginRenderPass(cmd, &render, VK_SUBPASS_CONTENTS_INLINE);
        VkDeviceSize offset = 0;
        vkCmdBindVertexBuffers(cmd, 0, 1, &mesh[poster].handle, &offset);
        vkCmdBindIndexBuffer(cmd, indices[poster].handle, 0, VK_INDEX_TYPE_UINT32);
        vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, layout, 0, 1, &textures, 0, nullptr);
        for (int shadow = poster == 2 ? 0 : 1; shadow >= 0; shadow--) {
            vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, shadow ? shadows : letters);
            for (int i = 0; i < count; ++i) {
                auto &l = data[i];
                if (l.push.placement[2] < .001f)
                    continue;
                l.push.material[2] = shadow;
                vkCmdPushConstants(cmd, layout, stages, 0, sizeof(Draw), &l.push);
                if (shadow)
                    vkCmdDraw(cmd, 4, 1, 0, 0);
                else
                    vkCmdDrawIndexed(cmd, uint32_t(l.count), 1, uint32_t(l.first), 0, 0);
            }
        }
        vkCmdEndRenderPass(cmd);
        CHECK(vkEndCommandBuffer(cmd));
        VkPipelineStageFlags wait = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO};
        submit.waitSemaphoreCount = 1;
        submit.pWaitSemaphores = &acquired;
        submit.pWaitDstStageMask = &wait;
        submit.commandBufferCount = 1;
        submit.pCommandBuffers = &cmd;
        submit.signalSemaphoreCount = 1;
        submit.pSignalSemaphores = &target.finished;
        CHECK(vkResetFences(device, 1, &fence));
        CHECK(vkQueueSubmit(queue, 1, &submit, fence));
        VkPresentInfoKHR present{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
        present.waitSemaphoreCount = 1;
        present.pWaitSemaphores = &target.finished;
        present.swapchainCount = 1;
        present.pSwapchains = &swapchain;
        present.pImageIndices = &idx;
        auto presented = vkQueuePresentKHR(queue, &present);
        if (presented == VK_ERROR_OUT_OF_DATE_KHR)
            return false;
        CHECK(presented);
        return true;
    }
};
} // namespace
extern "C" JNIEXPORT jlong JNICALL
Java_com_fabiosasso_lettrix_Vulkan_create(JNIEnv *env, jobject, jobject surface, jobject assets) {
    try {
        auto renderer = make_unique<Renderer>();
        auto window = ANativeWindow_fromSurface(env, surface);
        if (!window)
            throw runtime_error("Invalid surface");
        renderer->init(window, AAssetManager_fromJava(env, assets));
        return reinterpret_cast<jlong>(renderer.release());
    } catch (const exception &e) {
        env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), e.what());
        return 0;
    }
}
extern "C" JNIEXPORT jboolean JNICALL Java_com_fabiosasso_lettrix_Vulkan_render(JNIEnv *env, jobject,
                                                                                jlong ptr, jint poster,
                                                                                jobject buffer, jint count) {
    try {
        auto data = static_cast<Letter *>(env->GetDirectBufferAddress(buffer));
        if (!data || count < 0 || count > env->GetDirectBufferCapacity(buffer) / int(sizeof(Letter)) ||
            poster < 0 || poster > 2)
            throw runtime_error("Invalid draw data");
        return reinterpret_cast<Renderer *>(ptr)->draw(poster, data, count);
    } catch (const exception &e) {
        env->ThrowNew(env->FindClass("java/lang/IllegalStateException"), e.what());
        return false;
    }
}
extern "C" JNIEXPORT void JNICALL Java_com_fabiosasso_lettrix_Vulkan_destroy(JNIEnv *, jobject, jlong ptr) {
    delete reinterpret_cast<Renderer *>(ptr);
}
