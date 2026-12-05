module main

import math

#include <gsl/gsl_sf_bessel.h>
#include <gsl/gsl_sf_gamma.h>
#include <gsl/gsl_linalg.h>
#flag -lgsl -lgslcblas -lm

fn C.gsl_sf_bessel_J0(f64) f64
fn C.gsl_sf_gamma(f64) f64
fn C.gsl_matrix_alloc(uint, uint) voidptr
fn C.gsl_matrix_set(voidptr, uint, uint, f64)
fn C.gsl_matrix_free(voidptr)
fn C.gsl_vector_alloc(uint) voidptr
fn C.gsl_vector_set(voidptr, uint, f64)
fn C.gsl_vector_get(voidptr, uint) f64
fn C.gsl_vector_free(voidptr)
fn C.gsl_permutation_alloc(uint) voidptr
fn C.gsl_permutation_free(voidptr)
fn C.gsl_linalg_LU_decomp(voidptr, voidptr, &i32) i32
fn C.gsl_linalg_LU_solve(voidptr, voidptr, voidptr, voidptr) i32

fn main() {
	assert math.abs(C.gsl_sf_bessel_J0(0) - 1) < 1e-12
	assert math.abs(C.gsl_sf_gamma(6) - 120) < 1e-10
	matrix := C.gsl_matrix_alloc(2, 2)
	b := C.gsl_vector_alloc(2)
	x := C.gsl_vector_alloc(2)
	permutation := C.gsl_permutation_alloc(2)
	assert matrix != unsafe { nil } && b != unsafe { nil } && x != unsafe { nil } && permutation != unsafe { nil }
	defer {
		C.gsl_permutation_free(permutation)
		C.gsl_vector_free(x)
		C.gsl_vector_free(b)
		C.gsl_matrix_free(matrix)
	}
	C.gsl_matrix_set(matrix, 0, 0, 3)
	C.gsl_matrix_set(matrix, 0, 1, 1)
	C.gsl_matrix_set(matrix, 1, 0, 1)
	C.gsl_matrix_set(matrix, 1, 1, 2)
	C.gsl_vector_set(b, 0, 9)
	C.gsl_vector_set(b, 1, 8)
	mut sign := i32(0)
	assert C.gsl_linalg_LU_decomp(matrix, permutation, &sign) == 0
	assert C.gsl_linalg_LU_solve(matrix, permutation, b, x) == 0
	assert math.abs(C.gsl_vector_get(x, 0) - 2) < 1e-12
	assert math.abs(C.gsl_vector_get(x, 1) - 3) < 1e-12
	println('PASS target GSL special functions and actual LU factorization/linear solve')
}
