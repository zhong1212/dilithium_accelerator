//Header: dilithium_params.vh

`ifndef DILITHIUM_PARAMS_H
`define DILITHIUM_PARAMS_H

`define DILITHIUM_N   256
`define DILITHIUM_Q   23'd8380417
`define DILITHIUM_D   13
`define DILITHIUM_K   4
`define DILITHIUM_L   4
`define DILITHIUM_ETA 2

`define KECCAK_MODE_SHAKE128 4'd8
`define KECCAK_MODE_SHAKE256 4'd9

`define PK_WORDS 164  //pk = rho || t1
`define SK_WORDS 320  //sk = rho || k || tr || s1 || s2 || t0

`define ALU_MODE_NTT  2'd0
`define ALU_MODE_MAC  2'd1
`define ALU_MODE_INTT 2'd2

`endif

