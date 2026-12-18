/* SPDX-License-Identifier: GPL-3.0-or-later
 * Uma Race Studio: a small, per-instance QuickJS-NG bridge for Godot 4.5.
 * Godot's raw C ABI is used so the runtime needs no C++ bindings or C++ ABI.
 */
#include "gdextension_interface.h"
#include "quickjs.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdatomic.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef CRITICAL_SECTION UmaMutex;
static void mutex_init(UmaMutex *m) { InitializeCriticalSection(m); }
static void mutex_lock(UmaMutex *m) { EnterCriticalSection(m); }
static void mutex_unlock(UmaMutex *m) { LeaveCriticalSection(m); }
static void mutex_destroy(UmaMutex *m) { DeleteCriticalSection(m); }
static uint64_t monotonic_ms(void) { return GetTickCount64(); }
#define UMA_EXPORT __declspec(dllexport)
#else
#include <pthread.h>
#include <time.h>
typedef pthread_mutex_t UmaMutex;
static void mutex_init(UmaMutex *m) { pthread_mutex_init(m, NULL); }
static void mutex_lock(UmaMutex *m) { pthread_mutex_lock(m); }
static void mutex_unlock(UmaMutex *m) { pthread_mutex_unlock(m); }
static void mutex_destroy(UmaMutex *m) { pthread_mutex_destroy(m); }
static uint64_t monotonic_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000 + (uint64_t)t.tv_nsec / 1000000;
}
#define UMA_EXPORT __attribute__((visibility("default")))
#endif

/* Godot 4.5 String and StringName are pointer-sized on both 32- and 64-bit.
 * uintptr_t supplies their required alignment (unlike an unaligned byte array).
 */
typedef struct { uintptr_t opaque; } GodotString;
typedef struct { uintptr_t opaque; } GodotStringName;
typedef struct {
    GDExtensionObjectPtr object;
    JSRuntime *runtime;
    JSContext *context;
    UmaMutex mutex;
    char *last_error;
    uint64_t timeout_ms;
    uint64_t deadline_ms;
    int interrupt_reason; /* INTERRUPT_NONE, INTERRUPT_TIMEOUT or INTERRUPT_CANCEL */
    /* Set by cancel() from any thread without taking the mutex. It stays set
     * until reset(), so a cancel that arrives between calls is not lost.
     */
    atomic_int cancel_requested;
} UmaJsRuntime;

enum { INTERRUPT_NONE, INTERRUPT_TIMEOUT, INTERRUPT_CANCEL };
static const char CANCELLED_MESSAGE[] = "JavaScript evaluation was cancelled.";

static GDExtensionClassLibraryPtr library;
static GodotStringName runtime_class;
static GodotStringName parent_class;
static GDExtensionInterfaceStringNameNewWithLatin1Chars string_name_new;
static GDExtensionInterfaceStringNewWithUtf8CharsAndLen string_new_utf8;
static GDExtensionInterfaceStringToUtf8Chars string_to_utf8;
static GDExtensionInterfaceVariantNewNil variant_new_nil;
static GDExtensionInterfaceVariantGetType variant_get_type;
static GDExtensionVariantFromTypeConstructorFunc variant_from_string;
static GDExtensionVariantFromTypeConstructorFunc variant_from_bool;
static GDExtensionTypeFromVariantConstructorFunc variant_to_string;
static GDExtensionTypeFromVariantConstructorFunc variant_to_float;
static GDExtensionTypeFromVariantConstructorFunc variant_to_int;
static GDExtensionPtrDestructor string_destroy;
static GDExtensionPtrDestructor string_name_destroy;
static GDExtensionInterfaceClassdbConstructObject construct_object;
static GDExtensionInterfaceObjectSetInstance set_instance;
static GDExtensionInterfaceClassdbRegisterExtensionClass2 register_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
static GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;

static char *copy_bytes(const char *text, size_t length) {
    char *copy = (char *)malloc(length + 1);
    if (!copy) return NULL;
    memcpy(copy, text, length);
    copy[length] = 0;
    return copy;
}

static void set_error(UmaJsRuntime *self, const char *message) {
    char *copy = copy_bytes(message ? message : "", message ? strlen(message) : 0);
    free(self->last_error);
    self->last_error = copy;
}

static int interrupt_js(JSRuntime *rt, void *opaque) {
    (void)rt;
    UmaJsRuntime *self = (UmaJsRuntime *)opaque;
    if (atomic_load(&self->cancel_requested)) {
        self->interrupt_reason = INTERRUPT_CANCEL;
        return 1;
    }
    if (self->deadline_ms && monotonic_ms() >= self->deadline_ms) {
        self->interrupt_reason = INTERRUPT_TIMEOUT;
        return 1;
    }
    return 0;
}

static void close_context(UmaJsRuntime *self) {
    if (self->context) JS_FreeContext(self->context);
    if (self->runtime) JS_FreeRuntime(self->runtime);
    self->context = NULL;
    self->runtime = NULL;
    self->deadline_ms = 0;
}

static bool fresh_context(UmaJsRuntime *self) {
    close_context(self);
    set_error(self, "");
    self->runtime = JS_NewRuntime();
    if (!self->runtime) { set_error(self, "Could not allocate JavaScript runtime."); return false; }
    JS_SetMemoryLimit(self->runtime, (size_t)512 * 1024 * 1024);
    JS_SetMaxStackSize(self->runtime, 512 * 1024);
    JS_SetInterruptHandler(self->runtime, interrupt_js, self);
    self->context = JS_NewContext(self->runtime);
    if (!self->context) {
        close_context(self);
        set_error(self, "Could not allocate JavaScript context.");
        return false;
    }
    /* Do not install QuickJS libc/OS modules, file loaders, or network APIs. */
    return true;
}

static void capture_exception(UmaJsRuntime *self) {
    JSValue exception = JS_GetException(self->context);
    if (self->interrupt_reason == INTERRUPT_CANCEL) {
        set_error(self, CANCELLED_MESSAGE);
    } else if (self->interrupt_reason == INTERRUPT_TIMEOUT) {
        set_error(self, "JavaScript evaluation timed out. Increase set_timeout_seconds() for long batches.");
    } else {
        const char *message = JS_ToCString(self->context, exception);
        JSValue stack = JS_IsError(exception) ? JS_GetPropertyStr(self->context, exception, "stack") : JS_UNDEFINED;
        const char *trace = JS_IsString(stack) ? JS_ToCString(self->context, stack) : NULL;
        const char *description = message ? message : "JavaScript exception";
        size_t a = strlen(description);
        size_t b = trace ? strlen(trace) : 0;
        char *combined = (char *)malloc(a + b + 3);
        if (combined) {
            snprintf(combined, a + b + 3, "%s%s%s", description, b ? "\n" : "", trace ? trace : "");
            set_error(self, combined);
            free(combined);
        } else set_error(self, "JavaScript exception (could not allocate error details).");
        if (trace) JS_FreeCString(self->context, trace);
        JS_FreeValue(self->context, stack);
        if (message) JS_FreeCString(self->context, message);
    }
    JS_FreeValue(self->context, exception);
}

/* Returns a malloc-owned UTF-8 result, or NULL on failure. Empty success is a
 * non-NULL empty string. initialize() discards results but still checks errors.
 */
static char *eval_js(UmaJsRuntime *self, const char *source, size_t source_length, size_t *result_length, bool discard_result) {
    *result_length = 0;
    set_error(self, "");
    if (!self->context) { set_error(self, "JavaScript runtime is not initialized."); return NULL; }
    /* Contexts can move between threads serially. Each call refreshes QuickJS's
     * stack base; the per-instance mutex prevents concurrent use of one runtime.
     */
    if (atomic_load(&self->cancel_requested)) { set_error(self, CANCELLED_MESSAGE); return NULL; }
    JS_UpdateStackTop(self->runtime);
    self->interrupt_reason = INTERRUPT_NONE;
    self->deadline_ms = monotonic_ms() + self->timeout_ms;
    JSValue result = JS_Eval(self->context, source, source_length, "uma-runtime.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(result)) {
        capture_exception(self);
        self->deadline_ms = 0;
        return NULL;
    }
    if (JS_IsPromise(result)) {
        set_error(self, "UmaJsRuntime expects synchronous expressions; Promise results are not supported.");
        JS_FreeValue(self->context, result);
        self->deadline_ms = 0;
        return NULL;
    }
    if (discard_result) {
        /* Loading a bundle must not execute its completion value's toString.
         * initialize() only promises to run source and report evaluation errors.
         */
        JS_FreeValue(self->context, result);
        self->deadline_ms = 0;
        char *empty = copy_bytes("", 0);
        if (!empty) set_error(self, "Could not allocate initialization result.");
        return empty;
    }
    size_t length = 0;
    const char *text = JS_ToCStringLen(self->context, &length, result);
    char *copy = text ? copy_bytes(text, length) : NULL;
    if (!text) capture_exception(self);
    else if (!copy) set_error(self, "Could not allocate JavaScript result string.");
    if (text) JS_FreeCString(self->context, text);
    JS_FreeValue(self->context, result);
    self->deadline_ms = 0;
    if (copy) *result_length = length;
    return copy;
}

enum { METHOD_INITIALIZE, METHOD_EVALUATE, METHOD_ERROR, METHOD_RESET, METHOD_TIMEOUT, METHOD_CANCEL };

static char *godot_utf8(GDExtensionConstStringPtr value, size_t *length) {
    GDExtensionInt count = string_to_utf8(value, NULL, 0);
    if (count < 0 || (uint64_t)count > SIZE_MAX - 1) return NULL;
    char *bytes = (char *)malloc((size_t)count + 1);
    if (!bytes) return NULL;
    string_to_utf8(value, bytes, count);
    bytes[count] = 0;
    *length = (size_t)count;
    return bytes;
}

static void invoke(UmaJsRuntime *self, int method, GDExtensionConstStringPtr source,
                   double seconds, GDExtensionBool *boolean, char **text, size_t *length) {
    *boolean = false;
    *text = NULL;
    *length = 0;
    if (method == METHOD_CANCEL) {
        /* Deliberately lock-free: the evaluating thread holds the mutex. */
        atomic_store(&self->cancel_requested, 1);
        return;
    }
    mutex_lock(&self->mutex);
    if (method == METHOD_RESET) {
        atomic_store(&self->cancel_requested, 0);
        fresh_context(self);
    } else if (method == METHOD_TIMEOUT) {
        if (isfinite(seconds) && seconds >= 0.01 && seconds <= 3600.0) {
            self->timeout_ms = (uint64_t)(seconds * 1000.0);
            set_error(self, "");
        } else set_error(self, "Timeout must be between 0.01 and 3600 seconds.");
    } else if (method == METHOD_ERROR) {
        const char *error = self->last_error ? self->last_error : "";
        *length = strlen(error);
        *text = copy_bytes(error, *length);
    } else {
        size_t input_length = 0;
        char *input = godot_utf8(source, &input_length);
        if (!input) set_error(self, "Could not allocate JavaScript source string.");
        else {
            bool ready = method != METHOD_INITIALIZE || fresh_context(self);
            if (ready) {
                *text = eval_js(self, input, input_length, length, method == METHOD_INITIALIZE);
                *boolean = *text != NULL;
            }
            free(input);
        }
    }
    mutex_unlock(&self->mutex);
}

static void ptrcall(void *userdata, GDExtensionClassInstancePtr instance,
                    const GDExtensionConstTypePtr *arguments, GDExtensionTypePtr result) {
    int method = (int)(uintptr_t)userdata;
    GDExtensionBool boolean;
    char *text;
    size_t length;
    invoke((UmaJsRuntime *)instance, method,
           method == METHOD_INITIALIZE || method == METHOD_EVALUATE ? arguments[0] : NULL,
           method == METHOD_TIMEOUT ? *(const double *)arguments[0] : 0.0,
           &boolean, &text, &length);
    if (method == METHOD_INITIALIZE) *(GDExtensionBool *)result = boolean;
    else if (method == METHOD_EVALUATE || method == METHOD_ERROR) {
        string_destroy(result);
        string_new_utf8(result, text ? text : "", (GDExtensionInt)length);
    }
    free(text);
}

static void call(void *userdata, GDExtensionClassInstancePtr instance,
                 const GDExtensionConstVariantPtr *arguments, GDExtensionInt count,
                 GDExtensionVariantPtr result, GDExtensionCallError *error) {
    int method = (int)(uintptr_t)userdata;
    int required = method == METHOD_INITIALIZE || method == METHOD_EVALUATE || method == METHOD_TIMEOUT ? 1 : 0;
    error->error = GDEXTENSION_CALL_OK;
    if (!instance || count != required) {
        error->error = !instance ? GDEXTENSION_CALL_ERROR_INSTANCE_IS_NULL : count < required ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = required;
        variant_new_nil(result);
        return;
    }
    GodotString input = {0};
    double seconds = 0.0;
    bool has_input = method == METHOD_INITIALIZE || method == METHOD_EVALUATE;
    if (required) {
        GDExtensionVariantType type = variant_get_type(arguments[0]);
        GDExtensionVariantType expected = has_input ? GDEXTENSION_VARIANT_TYPE_STRING : GDEXTENSION_VARIANT_TYPE_FLOAT;
        if (type != expected && !(method == METHOD_TIMEOUT && type == GDEXTENSION_VARIANT_TYPE_INT)) {
            error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
            error->argument = 0;
            error->expected = expected;
            variant_new_nil(result);
            return;
        }
        if (has_input) variant_to_string(&input, (GDExtensionVariantPtr)arguments[0]);
        else if (type == GDEXTENSION_VARIANT_TYPE_INT) {
            int64_t integer;
            variant_to_int(&integer, (GDExtensionVariantPtr)arguments[0]);
            seconds = (double)integer;
        } else variant_to_float(&seconds, (GDExtensionVariantPtr)arguments[0]);
    }
    GDExtensionBool boolean;
    char *text;
    size_t length;
    invoke((UmaJsRuntime *)instance, method, &input, seconds, &boolean, &text, &length);
    if (has_input) string_destroy(&input);
    if (method == METHOD_INITIALIZE) variant_from_bool(result, &boolean);
    else if (method == METHOD_EVALUATE || method == METHOD_ERROR) {
        GodotString returned;
        string_new_utf8(&returned, text ? text : "", (GDExtensionInt)length);
        variant_from_string(result, &returned);
        string_destroy(&returned);
    } else variant_new_nil(result);
    free(text);
}

static GDExtensionObjectPtr create_instance(void *userdata) {
    (void)userdata;
    UmaJsRuntime *self = (UmaJsRuntime *)calloc(1, sizeof(UmaJsRuntime));
    if (!self) return NULL;
    mutex_init(&self->mutex);
    atomic_init(&self->cancel_requested, 0);
    self->timeout_ms = 60000;
    fresh_context(self);
    self->object = construct_object(&parent_class);
    set_instance(self->object, &runtime_class, self);
    return self->object;
}

static void free_instance(void *userdata, GDExtensionClassInstancePtr instance) {
    (void)userdata;
    UmaJsRuntime *self = (UmaJsRuntime *)instance;
    close_context(self);
    free(self->last_error);
    mutex_destroy(&self->mutex);
    free(self);
}

typedef struct {
    GodotStringName name;
    GodotStringName class_name;
    GodotString hint;
    GDExtensionPropertyInfo info;
} Property;

static void property_init(Property *property, GDExtensionVariantType type, const char *name) {
    string_name_new(&property->name, name, false);
    string_name_new(&property->class_name, "", false);
    string_new_utf8(&property->hint, "", 0);
    property->info = (GDExtensionPropertyInfo){
        .type = type, .name = &property->name, .class_name = &property->class_name,
        .hint = 0, .hint_string = &property->hint, .usage = 6
    };
}

static void property_destroy(Property *property) {
    string_name_destroy(&property->name);
    string_name_destroy(&property->class_name);
    string_destroy(&property->hint);
}

static void bind_method(int id, const char *name, GDExtensionVariantType return_type,
                        GDExtensionVariantType argument_type, const char *argument_name) {
    GodotStringName method_name;
    string_name_new(&method_name, name, false);
    Property returned, argument;
    property_init(&returned, return_type, "");
    property_init(&argument, argument_type, argument_name ? argument_name : "");
    GDExtensionClassMethodArgumentMetadata metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    GDExtensionClassMethodInfo info = {
        .name = &method_name,
        .method_userdata = (void *)(uintptr_t)id,
        .call_func = call,
        .ptrcall_func = ptrcall,
        .method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT,
        .has_return_value = return_type != GDEXTENSION_VARIANT_TYPE_NIL,
        .return_value_info = &returned.info,
        .return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
        .argument_count = argument_name ? 1 : 0,
        .arguments_info = argument_name ? &argument.info : NULL,
        .arguments_metadata = argument_name ? &metadata : NULL,
    };
    register_method(library, &runtime_class, &info);
    property_destroy(&argument);
    property_destroy(&returned);
    string_name_destroy(&method_name);
}

static void initialize_extension(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    string_name_new(&runtime_class, "UmaJsRuntime", false);
    string_name_new(&parent_class, "RefCounted", false);
    GDExtensionClassCreationInfo2 info = {
        .is_exposed = true,
        .create_instance_func = create_instance,
        .free_instance_func = free_instance,
    };
    register_class(library, &runtime_class, &parent_class, &info);
    bind_method(METHOD_INITIALIZE, "initialize", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_STRING, "source");
    bind_method(METHOD_EVALUATE, "evaluate", GDEXTENSION_VARIANT_TYPE_STRING, GDEXTENSION_VARIANT_TYPE_STRING, "expression");
    bind_method(METHOD_ERROR, "get_last_error", GDEXTENSION_VARIANT_TYPE_STRING, GDEXTENSION_VARIANT_TYPE_NIL, NULL);
    bind_method(METHOD_RESET, "reset", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_NIL, NULL);
    bind_method(METHOD_TIMEOUT, "set_timeout_seconds", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_FLOAT, "seconds");
    bind_method(METHOD_CANCEL, "cancel", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_NIL, NULL);
}

static void deinitialize_extension(void *userdata, GDExtensionInitializationLevel level) {
    (void)userdata;
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    unregister_class(library, &runtime_class);
    string_name_destroy(&runtime_class);
    string_name_destroy(&parent_class);
}

#define LOAD(variable, type, name) do { variable = (type)get_proc(name); if (!variable) return false; } while (0)

UMA_EXPORT GDExtensionBool uma_js_runtime_init(GDExtensionInterfaceGetProcAddress get_proc,
                                              GDExtensionClassLibraryPtr class_library,
                                              GDExtensionInitialization *initialization) {
    library = class_library;
    LOAD(string_name_new, GDExtensionInterfaceStringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars");
    LOAD(string_new_utf8, GDExtensionInterfaceStringNewWithUtf8CharsAndLen, "string_new_with_utf8_chars_and_len");
    LOAD(string_to_utf8, GDExtensionInterfaceStringToUtf8Chars, "string_to_utf8_chars");
    LOAD(variant_new_nil, GDExtensionInterfaceVariantNewNil, "variant_new_nil");
    LOAD(variant_get_type, GDExtensionInterfaceVariantGetType, "variant_get_type");
    LOAD(construct_object, GDExtensionInterfaceClassdbConstructObject, "classdb_construct_object");
    LOAD(set_instance, GDExtensionInterfaceObjectSetInstance, "object_set_instance");
    LOAD(register_class, GDExtensionInterfaceClassdbRegisterExtensionClass2, "classdb_register_extension_class2");
    LOAD(register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method");
    LOAD(unregister_class, GDExtensionInterfaceClassdbUnregisterExtensionClass, "classdb_unregister_extension_class");
    GDExtensionInterfaceGetVariantFromTypeConstructor from_type;
    GDExtensionInterfaceGetVariantToTypeConstructor to_type;
    GDExtensionInterfaceVariantGetPtrDestructor get_destructor;
    LOAD(from_type, GDExtensionInterfaceGetVariantFromTypeConstructor, "get_variant_from_type_constructor");
    LOAD(to_type, GDExtensionInterfaceGetVariantToTypeConstructor, "get_variant_to_type_constructor");
    LOAD(get_destructor, GDExtensionInterfaceVariantGetPtrDestructor, "variant_get_ptr_destructor");
    variant_from_string = from_type(GDEXTENSION_VARIANT_TYPE_STRING);
    variant_from_bool = from_type(GDEXTENSION_VARIANT_TYPE_BOOL);
    variant_to_string = to_type(GDEXTENSION_VARIANT_TYPE_STRING);
    variant_to_float = to_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
    variant_to_int = to_type(GDEXTENSION_VARIANT_TYPE_INT);
    string_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING);
    string_name_destroy = get_destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    initialization->initialize = initialize_extension;
    initialization->deinitialize = deinitialize_extension;
    initialization->userdata = NULL;
    initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    return true;
}
