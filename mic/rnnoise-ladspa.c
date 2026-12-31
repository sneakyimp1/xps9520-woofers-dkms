// SPDX-License-Identifier: GPL-2.0-or-later
// Minimal LADSPA wrapper around the system's librnnoise, so PipeWire's filter-chain can use it.
// One mono input, one mono output, 48 kHz only. Adds 480 samples (10 ms) of delay on top of RNNoise's own.
// The LADSPA and RNNoise declarations are written out so no -devel packages are needed.
#include <stdlib.h>
#include <string.h>

typedef struct DenoiseState DenoiseState;
extern DenoiseState *rnnoise_create(void *model);
extern void rnnoise_destroy(DenoiseState *st);
extern float rnnoise_process_frame(DenoiseState *st, float *out, const float *in);
extern int rnnoise_get_frame_size(void);

// LADSPA 1.1 ABI
typedef void *LADSPA_Handle;
typedef struct { int hints; float lower, upper; } LADSPA_PortRangeHint;
typedef struct LADSPA_Descriptor {
	unsigned long UniqueID;
	const char *Label;
	int Properties;
	const char *Name, *Maker, *Copyright;
	unsigned long PortCount;
	const int *PortDescriptors;
	const char *const *PortNames;
	const LADSPA_PortRangeHint *PortRangeHints;
	void *ImplementationData;
	LADSPA_Handle (*instantiate)(const struct LADSPA_Descriptor *, unsigned long rate);
	void (*connect_port)(LADSPA_Handle, unsigned long port, float *data);
	void (*activate)(LADSPA_Handle);
	void (*run)(LADSPA_Handle, unsigned long count);
	void (*run_adding)(LADSPA_Handle, unsigned long count);
	void (*set_run_adding_gain)(LADSPA_Handle, float gain);
	void (*deactivate)(LADSPA_Handle);
	void (*cleanup)(LADSPA_Handle);
} LADSPA_Descriptor;
enum { PORT_INPUT = 1, PORT_OUTPUT = 2, PORT_AUDIO = 8 };

#define FRAME 480

struct plugin {
	DenoiseState *st;
	float *port[2];
	float in[FRAME], out[FRAME];
	int pos;
};

static LADSPA_Handle instantiate(const LADSPA_Descriptor *d, unsigned long rate)
{
	struct plugin *p;

	(void)d;
	if (rate != 48000 || rnnoise_get_frame_size() != FRAME)
		return NULL;
	p = calloc(1, sizeof(*p));
	if (p && !(p->st = rnnoise_create(NULL))) {
		free(p);
		p = NULL;
	}
	return p;
}

static void connect_port(LADSPA_Handle h, unsigned long port, float *data)
{
	if (port < 2)
		((struct plugin *)h)->port[port] = data;
}

static void activate(LADSPA_Handle h)
{
	struct plugin *p = h;

	memset(p->in, 0, sizeof(p->in));
	memset(p->out, 0, sizeof(p->out));
	p->pos = 0;
}

static void run(LADSPA_Handle h, unsigned long count)
{
	struct plugin *p = h;
	const float *in = p->port[0];
	float *out = p->port[1];

	for (unsigned long i = 0; i < count; i++) {
		float x = in[i];	// in and out may be the same buffer

		out[i] = p->out[p->pos] / 32768.0f;
		p->in[p->pos] = x * 32768.0f;	// RNNoise works on 16-bit scale
		if (++p->pos == FRAME) {
			rnnoise_process_frame(p->st, p->out, p->in);
			p->pos = 0;
		}
	}
}

static void cleanup(LADSPA_Handle h)
{
	rnnoise_destroy(((struct plugin *)h)->st);
	free(h);
}

static const int ports[] = { PORT_INPUT | PORT_AUDIO, PORT_OUTPUT | PORT_AUDIO };
static const char *const names[] = { "Input", "Output" };
static const LADSPA_PortRangeHint hints[2];
static const LADSPA_Descriptor descriptor = {
	.UniqueID = 9520, .Label = "rnnoise_mono", .Name = "RNNoise (mono)",
	.Maker = "xps9520-woofers-dkms", .Copyright = "GPL-2.0-or-later",
	.PortCount = 2, .PortDescriptors = ports, .PortNames = names, .PortRangeHints = hints,
	.instantiate = instantiate, .connect_port = connect_port, .activate = activate,
	.run = run, .cleanup = cleanup,
};

__attribute__((visibility("default")))
const LADSPA_Descriptor *ladspa_descriptor(unsigned long index)
{
	return index ? NULL : &descriptor;
}
