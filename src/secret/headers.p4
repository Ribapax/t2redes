#ifndef _HEADERS_
    #define _HEADERS_

#include <core.p4>
#include <v1model.p4>

#if __TARGET_TOFINO__ == 3
#include <t3na.p4>
#elif __TARGET_TOFINO__ == 2
#include <t2na.p4>
#else
#include <tna.p4>
#endif

typedef bit<48> mac_addr_t;
typedef bit<16> ether_type_t;

// EtherTypes experimentais para separar configuracao e trafego.
// A ideia segue os exercicios de tunelamento/calculadora dos tutoriais P4:
// criar um cabecalho proprio e escolher o parser pelo campo ether_type.
const ether_type_t ETHERTYPE_SECRET_SET = 0x88B5;
const ether_type_t ETHERTYPE_SECRET_MSG = 0x88B6;

header ethernet_h {
    mac_addr_t dst_addr;
    mac_addr_t src_addr;
    bit<16> ether_type;
}

// O token pedido no README tem 16 bytes. Como a dica do enunciado avisa que
// registradores no Tofino armazenam valores de ate 32 bits, o token e dividido
// em quatro palavras de 32 bits.
header secret_token_h {
    bit<32> token0;
    bit<32> token1;
    bit<32> token2;
    bit<32> token3;
}

struct header_t {
    ethernet_h ethernet;
    secret_token_h secret_set;
    secret_token_h secret_msg;
}

// Variáveis metadados auxiliares, caso ache necessário utilizá-las
struct metadata_t {
    bit<32> aux1;
    bit<32> aux2;
    bit<32> aux3;
    bit<32> aux4;
    bit<128> aux5;
}

#endif /* _HEADERS_ */
