/*
 * gd_shim.cpp - exception-guarded C wrappers around the OCG_* API.
 *
 * ygopro-core is C++ (with Lua built as C++, using C++ exceptions). Rust
 * `extern "C"` frames must never be unwound through, so every OCG entry
 * point the extension calls is wrapped in try/catch here. On an exception
 * a negative sentinel is returned instead.
 *
 * The guarded LoadScript variant is also used from inside the script
 * reader callback (which is called BY the core, so an exception there
 * would already be inside C++ frames - guarded anyway for uniformity).
 */
#include "ocgapi.h"

#define GD_EXC -64

extern "C" {

int GD_OCG_CreateDuel(OCG_Duel* out_duel, const OCG_DuelOptions* options) {
	*out_duel = nullptr;
	int status;
	try {
		status = OCG_CreateDuel(out_duel, options);
	} catch (...) {
		*out_duel = nullptr;
		return GD_EXC;
	}
	return status;
}

void GD_OCG_DestroyDuel(OCG_Duel duel) {
	try {
		OCG_DestroyDuel(duel);
	} catch (...) {
		/* nothing we can do */
	}
}

void GD_OCG_DuelNewCard(OCG_Duel duel, const OCG_NewCardInfo* info) {
	try {
		OCG_DuelNewCard(duel, info);
	} catch (...) {
	}
}

void GD_OCG_StartDuel(OCG_Duel duel) {
	try {
		OCG_StartDuel(duel);
	} catch (...) {
	}
}

int GD_OCG_DuelProcess(OCG_Duel duel) {
	try {
		return OCG_DuelProcess(duel);
	} catch (...) {
		return GD_EXC;
	}
}

void* GD_OCG_DuelGetMessage(OCG_Duel duel, uint32_t* length) {
	try {
		return OCG_DuelGetMessage(duel, length);
	} catch (...) {
		if (length)
			*length = 0;
		return nullptr;
	}
}

void GD_OCG_DuelSetResponse(OCG_Duel duel, const void* buffer, uint32_t length) {
	try {
		OCG_DuelSetResponse(duel, buffer, length);
	} catch (...) {
	}
}

int GD_OCG_LoadScript(OCG_Duel duel, const char* buffer, uint32_t length, const char* name) {
	try {
		return OCG_LoadScript(duel, buffer, length, name);
	} catch (...) {
		return 0;
	}
}

uint32_t GD_OCG_DuelQueryCount(OCG_Duel duel, uint8_t team, uint32_t loc) {
	try {
		return OCG_DuelQueryCount(duel, team, loc);
	} catch (...) {
		return 0;
	}
}

void* GD_OCG_DuelQuery(OCG_Duel duel, uint32_t* length, const OCG_QueryInfo* info) {
	try {
		return OCG_DuelQuery(duel, length, info);
	} catch (...) {
		if (length)
			*length = 0;
		return nullptr;
	}
}

void* GD_OCG_DuelQueryLocation(OCG_Duel duel, uint32_t* length, const OCG_QueryInfo* info) {
	try {
		return OCG_DuelQueryLocation(duel, length, info);
	} catch (...) {
		if (length)
			*length = 0;
		return nullptr;
	}
}

void* GD_OCG_DuelQueryField(OCG_Duel duel, uint32_t* length) {
	try {
		return OCG_DuelQueryField(duel, length);
	} catch (...) {
		if (length)
			*length = 0;
		return nullptr;
	}
}

} /* extern "C" */
