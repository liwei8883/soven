package main

import "C"

import "github.com/OpenMinis/minis-rclone/publicwatch"

// SovenPublicGET returns a JSON string released with MinisRcloneFreeString.
//
//export SovenPublicGET
func SovenPublicGET(kind, target, url *C.char) *C.char {
	return C.CString(publicwatch.Get(C.GoString(kind), C.GoString(target), C.GoString(url)))
}
