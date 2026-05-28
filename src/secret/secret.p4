#include <core.p4>
#if __TARGET_TOFINO__ == 3
#include <t3na.p4>
#elif __TARGET_TOFINO__ == 2
#include <t2na.p4>
#else
#include <tna.p4>
#endif

#include "headers.p4"
#include "parser.p4"


/* ===================================================== Ingress ===================================================== */


control SwitchIngress(
    /* User */
    inout header_t      hdr,
    inout metadata_t    meta,
    /* Intrinsic */
    in ingress_intrinsic_metadata_t                     ig_intr_md,
    in ingress_intrinsic_metadata_from_parser_t         ig_prsr_md,
    inout ingress_intrinsic_metadata_for_deparser_t     ig_dprsr_md,
    inout ingress_intrinsic_metadata_for_tm_t           ig_tm_md)
{
    /* Forward */
    action hit(PortId_t port) {
        ig_tm_md.ucast_egress_port = port;
    }

    action miss(bit<3> drop) {
        ig_dprsr_md.drop_ctl = drop;
    }

    table forward {
        key = {
            hdr.ethernet.dst_addr : exact;
        }

        actions = {
            hit;
            @defaultonly miss;
        }

        const default_action = miss(0x1);
        size = 1024;
    }

    /*
    Estado do switch: SRAM/modelo de registradores da TNA.
    O README pede um token de 16 bytes e da a dica de usar multiplos
    registradores porque cada valor tem ate 32 bits. Por isso sao quatro
    registradores para o token e um quinto para marcar que ele ja foi gravado.
    */
    Register<bit<32>, bit<1>> (1) secret_token0;
    Register<bit<32>, bit<1>> (1) secret_token1;
    Register<bit<32>, bit<1>> (1) secret_token2;
    Register<bit<32>, bit<1>> (1) secret_token3;
    Register<bit<32>, bit<1>> (1) secret_ready;

    action drop_packet() {
        ig_dprsr_md.drop_ctl = 1;
    }


    apply {
        /* Realiza roteamento MAC. Não excluir */
        forward.apply();

        if (hdr.secret_set.isValid()) {
            // Pacote de controle simples, como sugerido no README:
            // nao precisa alterar o control plane; o proprio pacote grava
            // o segredo nos registradores do data plane.
            secret_token0.write(0, hdr.secret_set.token0);
            secret_token1.write(0, hdr.secret_set.token1);
            secret_token2.write(0, hdr.secret_set.token2);
            secret_token3.write(0, hdr.secret_set.token3);
            secret_ready.write(0, 1);
            drop_packet();
        } else if (hdr.secret_msg.isValid()) {
            bit<32> ready;
            ready = secret_ready.read(0);
            meta.aux1 = secret_token0.read(0);
            meta.aux2 = secret_token1.read(0);
            meta.aux3 = secret_token2.read(0);
            meta.aux4 = secret_token3.read(0);

            if (ready != 1) {
                drop_packet();
            }
            if (hdr.secret_msg.token0 != meta.aux1) {
                drop_packet();
            }
            if (hdr.secret_msg.token1 != meta.aux2) {
                drop_packet();
            }
            if (hdr.secret_msg.token2 != meta.aux3) {
                drop_packet();
            }
            if (hdr.secret_msg.token3 != meta.aux4) {
                drop_packet();
            }
        } else {
            drop_packet();
        }
    }
}

/* ===================================================== Egress ===================================================== */

control SwitchEgress(
    /* User */
    inout header_t      hdr,
    inout metadata_t    meta,
    /* Intrinsic */
    in egress_intrinsic_metadata_t                      eg_intr_md,
    in egress_intrinsic_metadata_from_parser_t          eg_prsr_md,
    inout egress_intrinsic_metadata_for_deparser_t      eg_dprsr_md,
    inout egress_intrinsic_metadata_for_output_port_t   eg_oport_md)
{
    apply {}
}


/* ===================================================== Final Pipeline ===================================================== */
Pipeline(
    SwitchIngressParser(),
    SwitchIngress(),
    SwitchIngressDeparser(),
    SwitchEgressParser(),
    SwitchEgress(),
    SwitchEgressDeparser()
) pipe;

Switch(pipe) main;
