#include <android_native_app_glue.h>
#include <android/log.h>
#include <android/input.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <math.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define LOG_TAG "OdinEyes"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

#ifdef HAVE_ODIN_CORE
extern int32_t odineyes_demo_face_count(void);
#endif

typedef struct {
    EGLDisplay display;
    EGLSurface surface;
    EGLContext context;
    EGLConfig config;
    GLuint program;
    GLint mvp_location;
    GLint model_location;
    GLint light_location;
    GLuint vbo;
    int width;
    int height;
    float angle_x;
    float angle_y;
    float drag_x;
    float drag_y;
    bool dragging;
    double last_time;
} Engine;

static const char *VERTEX_SHADER =
    "#version 300 es\n"
    "layout(location=0) in vec3 aPosition;\n"
    "layout(location=1) in vec3 aNormal;\n"
    "uniform mat4 uMVP; uniform mat4 uModel;\n"
    "out vec3 vNormal;\n"
    "void main(){ gl_Position=uMVP*vec4(aPosition,1.0);"
    "vNormal=mat3(uModel)*aNormal; }\n";

static const char *FRAGMENT_SHADER =
    "#version 300 es\n"
    "precision mediump float; in vec3 vNormal; out vec4 outColor;\n"
    "uniform vec3 uLight;\n"
    "void main(){ float d=max(dot(normalize(vNormal),normalize(uLight)),0.0);"
    "float light=0.28+0.72*d; vec3 base=vec3(0.93,0.57,0.24);"
    "outColor=vec4(base*light,1.0); }\n";

/* Six cube faces, two triangles per face; each vertex is position + face normal. */
static const GLfloat CUBE[] = {
    -1,-1, 1,  0, 0, 1,   1,-1, 1,  0, 0, 1,   1, 1, 1,  0, 0, 1,
    -1,-1, 1,  0, 0, 1,   1, 1, 1,  0, 0, 1,  -1, 1, 1,  0, 0, 1,
     1,-1,-1,  0, 0,-1,  -1,-1,-1,  0, 0,-1,  -1, 1,-1,  0, 0,-1,
     1,-1,-1,  0, 0,-1,  -1, 1,-1,  0, 0,-1,   1, 1,-1,  0, 0,-1,
    -1,-1,-1, -1, 0, 0,  -1,-1, 1, -1, 0, 0,  -1, 1, 1, -1, 0, 0,
    -1,-1,-1, -1, 0, 0,  -1, 1, 1, -1, 0, 0,  -1, 1,-1, -1, 0, 0,
     1,-1, 1,  1, 0, 0,   1,-1,-1,  1, 0, 0,   1, 1,-1,  1, 0, 0,
     1,-1, 1,  1, 0, 0,   1, 1,-1,  1, 0, 0,   1, 1, 1,  1, 0, 0,
    -1, 1, 1,  0, 1, 0,   1, 1, 1,  0, 1, 0,   1, 1,-1,  0, 1, 0,
    -1, 1, 1,  0, 1, 0,   1, 1,-1,  0, 1, 0,  -1, 1,-1,  0, 1, 0,
    -1,-1,-1,  0,-1,0,   1,-1,-1,  0,-1,0,   1,-1, 1,  0,-1,0,
    -1,-1,-1,  0,-1,0,   1,-1, 1,  0,-1,0,  -1,-1, 1,  0,-1,0
};

static void identity(float m[16]) {
    memset(m, 0, 16 * sizeof(float));
    m[0] = m[5] = m[10] = m[15] = 1.0f;
}

static void multiply(float out[16], const float a[16], const float b[16]) {
    float r[16];
    for (int c = 0; c < 4; ++c)
        for (int row = 0; row < 4; ++row)
            r[c * 4 + row] = a[0 * 4 + row] * b[c * 4 + 0]
                           + a[1 * 4 + row] * b[c * 4 + 1]
                           + a[2 * 4 + row] * b[c * 4 + 2]
                           + a[3 * 4 + row] * b[c * 4 + 3];
    memcpy(out, r, sizeof(r));
}

static void perspective(float m[16], float fovy, float aspect, float near_z, float far_z) {
    float f = 1.0f / tanf(fovy * 0.5f);
    memset(m, 0, 16 * sizeof(float));
    m[0] = f / aspect;
    m[5] = f;
    m[10] = (far_z + near_z) / (near_z - far_z);
    m[11] = -1.0f;
    m[14] = (2.0f * far_z * near_z) / (near_z - far_z);
}

static GLuint compile_shader(GLenum type, const char *source) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    GLint ok = GL_FALSE;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[1024];
        glGetShaderInfoLog(shader, sizeof(log), NULL, log);
        LOGE("Shader compilation failed: %s", log);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

static bool create_program(Engine *e) {
    GLuint vs = compile_shader(GL_VERTEX_SHADER, VERTEX_SHADER);
    GLuint fs = compile_shader(GL_FRAGMENT_SHADER, FRAGMENT_SHADER);
    if (!vs || !fs) return false;
    e->program = glCreateProgram();
    glAttachShader(e->program, vs);
    glAttachShader(e->program, fs);
    glLinkProgram(e->program);
    glDeleteShader(vs);
    glDeleteShader(fs);
    GLint ok = GL_FALSE;
    glGetProgramiv(e->program, GL_LINK_STATUS, &ok);
    if (!ok) {
        char log[1024];
        glGetProgramInfoLog(e->program, sizeof(log), NULL, log);
        LOGE("Program link failed: %s", log);
        return false;
    }
    e->mvp_location = glGetUniformLocation(e->program, "uMVP");
    e->model_location = glGetUniformLocation(e->program, "uModel");
    e->light_location = glGetUniformLocation(e->program, "uLight");
    glGenBuffers(1, &e->vbo);
    glBindBuffer(GL_ARRAY_BUFFER, e->vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(CUBE), CUBE, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 6 * sizeof(GLfloat), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 6 * sizeof(GLfloat),
                          (void *)(3 * sizeof(GLfloat)));
    return true;
}

static void destroy_display(Engine *e) {
    if (e->display != EGL_NO_DISPLAY) {
        eglMakeCurrent(e->display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (e->context != EGL_NO_CONTEXT) eglDestroyContext(e->display, e->context);
        if (e->surface != EGL_NO_SURFACE) eglDestroySurface(e->display, e->surface);
        eglTerminate(e->display);
    }
    e->display = EGL_NO_DISPLAY;
    e->surface = EGL_NO_SURFACE;
    e->context = EGL_NO_CONTEXT;
}

static bool init_display(Engine *e, ANativeWindow *window) {
    const EGLint attrs[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_BLUE_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_RED_SIZE, 8,
        EGL_DEPTH_SIZE, 16, EGL_NONE
    };
    const EGLint context_attrs[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    EGLint count = 0;
    e->display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (e->display == EGL_NO_DISPLAY || !eglInitialize(e->display, NULL, NULL)) return false;
    if (!eglChooseConfig(e->display, attrs, &e->config, 1, &count) || count == 0) return false;
    e->surface = eglCreateWindowSurface(e->display, e->config, window, NULL);
    e->context = eglCreateContext(e->display, e->config, EGL_NO_CONTEXT, context_attrs);
    if (e->surface == EGL_NO_SURFACE || e->context == EGL_NO_CONTEXT) return false;
    if (!eglMakeCurrent(e->display, e->surface, e->surface, e->context)) return false;
    eglQuerySurface(e->display, e->surface, EGL_WIDTH, &e->width);
    eglQuerySurface(e->display, e->surface, EGL_HEIGHT, &e->height);
    glViewport(0, 0, e->width, e->height);
    glEnable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    if (!create_program(e)) return false;
    LOGI("OpenGL ES %s initialized (%dx%d)", glGetString(GL_VERSION), e->width, e->height);
    return true;
}

static void render_frame(Engine *e, double now) {
    if (e->last_time == 0.0) e->last_time = now;
    float dt = (float)(now - e->last_time);
    if (dt > 0.05f) dt = 0.05f;
    e->last_time = now;
    e->angle_y += dt * 0.65f;
    if (!e->dragging) e->angle_x += dt * 0.18f;

    glViewport(0, 0, e->width, e->height);
    glClearColor(0.42f, 0.72f, 0.96f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

    float sx = sinf(e->angle_x), cx = cosf(e->angle_x);
    float sy = sinf(e->angle_y), cy = cosf(e->angle_y);
    float rx[16], ry[16], model[16], view[16], projection[16], vp[16], mvp[16];
    identity(rx); identity(ry); identity(view);
    rx[5] = cx; rx[6] = sx; rx[9] = -sx; rx[10] = cx;
    ry[0] = cy; ry[2] = -sy; ry[8] = sy; ry[10] = cy;
    multiply(model, ry, rx);
    view[14] = -4.2f;
    float aspect = e->height > 0 ? (float)e->width / (float)e->height : 1.0f;
    perspective(projection, 0.82f, aspect, 0.1f, 100.0f);
    multiply(vp, projection, view);
    multiply(mvp, vp, model);

    glUseProgram(e->program);
    glUniformMatrix4fv(e->mvp_location, 1, GL_FALSE, mvp);
    glUniformMatrix4fv(e->model_location, 1, GL_FALSE, model);
    glUniform3f(e->light_location, -0.45f, 0.8f, 0.6f);
    glBindBuffer(GL_ARRAY_BUFFER, e->vbo);
    glEnableVertexAttribArray(0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 6 * sizeof(GLfloat), (void *)0);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 6 * sizeof(GLfloat),
                          (void *)(3 * sizeof(GLfloat)));
    glDrawArrays(GL_TRIANGLES, 0, 36);
    eglSwapBuffers(e->display, e->surface);
}

static void handle_cmd(struct android_app *app, int32_t cmd) {
    Engine *e = (Engine *)app->userData;
    if (!e) return;
    switch (cmd) {
    case APP_CMD_INIT_WINDOW:
        if (app->window && init_display(e, app->window))
            LOGI("OdinEyes renderer ready");
        else
            LOGE("Failed to initialize EGL/GLES3");
        break;
    case APP_CMD_TERM_WINDOW:
        if (e->program) { glDeleteProgram(e->program); e->program = 0; }
        if (e->vbo) { glDeleteBuffers(1, &e->vbo); e->vbo = 0; }
        destroy_display(e);
        break;
    }
}

static int32_t handle_input(struct android_app *app, AInputEvent *event) {
    Engine *e = (Engine *)app->userData;
    if (!e || AInputEvent_getType(event) != AINPUT_EVENT_TYPE_MOTION) return 0;
    int32_t action = AMotionEvent_getAction(event) & AMOTION_EVENT_ACTION_MASK;
    float x = AMotionEvent_getX(event, 0);
    float y = AMotionEvent_getY(event, 0);
    if (action == AMOTION_EVENT_ACTION_DOWN) {
        e->dragging = true;
        e->drag_x = x;
        e->drag_y = y;
        return 1;
    }
    if (action == AMOTION_EVENT_ACTION_MOVE && e->dragging) {
        float scale = 0.008f;
        e->angle_y += (x - e->drag_x) * scale;
        e->angle_x += (y - e->drag_y) * scale;
        e->drag_x = x;
        e->drag_y = y;
        return 1;
    }
    if (action == AMOTION_EVENT_ACTION_UP || action == AMOTION_EVENT_ACTION_CANCEL) {
        e->dragging = false;
        return 1;
    }
    return 0;
}

void android_main(struct android_app *app) {
    app_dummy();
    Engine engine;
    memset(&engine, 0, sizeof(engine));
    engine.display = EGL_NO_DISPLAY;
    engine.surface = EGL_NO_SURFACE;
    engine.context = EGL_NO_CONTEXT;
    app->userData = &engine;
    app->onAppCmd = handle_cmd;
    app->onInputEvent = handle_input;

#ifdef HAVE_ODIN_CORE
    LOGI("Odin core demo visible faces: %d", odineyes_demo_face_count());
#else
    LOGI("Odin core bridge unavailable; running standalone GLES3 viewer");
#endif

    while (!app->destroyRequested) {
        int events;
        struct android_poll_source *source;
        int timeout = (engine.display != EGL_NO_DISPLAY && engine.surface != EGL_NO_SURFACE) ? 0 : -1;
        while (ALooper_pollOnce(timeout, NULL, &events, (void **)&source) >= 0) {
            if (source) source->process(app, source);
            if (app->destroyRequested) break;
            timeout = 0;
        }
        if (app->destroyRequested) break;
        if (engine.display != EGL_NO_DISPLAY && engine.surface != EGL_NO_SURFACE &&
            engine.context != EGL_NO_CONTEXT) {
            struct timespec now;
            clock_gettime(CLOCK_MONOTONIC, &now);
            render_frame(&engine, (double)now.tv_sec + (double)now.tv_nsec / 1000000000.0);
        }
    }
    if (engine.program) glDeleteProgram(engine.program);
    if (engine.vbo) glDeleteBuffers(1, &engine.vbo);
    destroy_display(&engine);
}
