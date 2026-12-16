# Caso: statement de conciliación (datos originales)

Registro del caso tal como se recibió: contexto, error, statement, schemas y el correo de diagnóstico enviado al equipo de desarrollo.

Este archivo corresponde a la **versión 1** del statement. La versión 2 y su revisión están en [statement-v2.md](statement-v2.md), y su explicación parte por parte en [statement-v2-explicado.md](statement-v2-explicado.md).

Análisis relacionado en esta carpeta:

- [reconciliacion-sink-append-only.md](reconciliacion-sink-append-only.md): causa del error, opciones de solución y preguntas para el equipo owner.
- [reconciliacion-statement-explicado.md](reconciliacion-statement-explicado.md): explicación del statement parte por parte.
- [reconciliacion-statement.drawio](reconciliacion-statement.drawio) / [reconciliacion-statement.png](reconciliacion-statement.png): diagrama del flujo.

## 1. Contexto

| | |
|---|---|
| Plataforma | Confluent Cloud for Apache Flink (compute pool serverless) |
| Cluster Kafka | Dedicated, `AZURE_EU2_DESA_KAFKA01` en el environment `bcp_desa` |
| Ambiente donde ocurre | Desarrollo (`bcp_desa`), entorno distinto al de este workspace |
| Responsable del statement | Equipo de desarrollo owner del statement |
| Rol de PEVE | Equipo de plataforma Confluent Cloud: diagnóstico y apoyo. La corrección es del equipo de desarrollo |
| Consumidor del topic destino | Microservicio Java Quarkus. Deserializa con Avro y Schema Registry, lee solo el value. No se sabe si está operativo |
| Estado | Diagnóstico enviado. Decisión pendiente del equipo owner: correcciones por orden o un único resultado final ([detalle](reconciliacion-sink-append-only.md#81-decisión-pendiente-bloquea-todo-lo-demás)) |

## 2. Error

```text
Error: Table sink 'bcp_desa.AZURE_EU2_DESA_KAFKA01.azc-apti-online-account-reconciliation' does not support consuming update and delete changes. Use a table with a retract changelog mode, or with a PRIMARY KEY and an upsert changelog mode, or change the query so that it only produces inserts. Produced by node: GroupAggregate(groupBy=[operationNumber, operationType, payeeAccountReference, transfer, transaction, termId, movementDate, movementTime, orderStatusIdentifier, amount, payerReference, payeeReference, payerAccountReference, feeReference, event_time, tupiStatus], select=[operationNumber, operationType, payeeAccountReference, transfer, transaction, termId, movementDate, movementTime, orderStatusIdentifier, amount, payerReference, payeeReference, payerAccountReference, feeReference, event_time, tupiStatus, MAX($f16) AS coreFound, MAX($f17) AS coreHasReversal, MAX($f18) AS coreHasNormal])
```

## 3. Statement

```sql
INSERT INTO `azc-apti-online-account-reconciliation` (
    amount,
    payerReference,
    payerAccountReference,
    payeeReference,
    payeeAccountReference,
    transfer,
    feeReference,
    transaction,
    termId,
    operationNumber,
    operationType,
    orderStatusIdentifier,            
    reconciliationStatus,
    reconciliationFlag
)
WITH tupi_ranked AS (
    SELECT
        CAST(amount.amountValue AS DOUBLE) AS movementAmount,
        movementDate,
        movementTime,
        amount,
        payerReference,
        payerAccountReference,
        payeeReference,
        payeeAccountReference,
        transfer,
        feeReference,
        transaction,
        termId,
        operationNumber,
        operationType,
        orderStatusIdentifier,
        TO_TIMESTAMP(CONCAT(transfer.movementDate, ' ', transfer.movementTime),'ddMMyyyy HH:mm:ss') AS event_time
    FROM `azc-apti-payment-order`
    where 
    COALESCE(termId, '') <> 'TUPIREG'
    and orderStatusIdentifier IN ('COMPLETED','REJECTED','DEEMED')
),
tupi_final AS (
    SELECT
        movementAmount,
        movementDate,
        movementTime,
        amount,
        payerReference,
        payerAccountReference,
        payeeReference,
        payeeAccountReference,
        transfer,
        feeReference,
        transaction,
        termId,
        operationNumber,
        operationType,
        orderStatusIdentifier,
        event_time,
        CASE
            WHEN UPPER(orderStatusIdentifier) IN ('COMPLETED') THEN 'ACCEPTED'
            WHEN UPPER(orderStatusIdentifier) IN ('REJECTED') THEN 'REJECTED'
            WHEN UPPER(orderStatusIdentifier) IN ('DEEMED') THEN 'DEEMED'
            ELSE 'PENDING'
        END AS tupiStatus
    FROM tupi_ranked
),
core_final AS (
    SELECT
        operationNumber,
        tbr,
        operationType,
        TRY_CAST(REPLACE(movementAmount, ',', '.') AS DOUBLE) AS movementAmount,
        termId,
        movementDate,
        TO_TIMESTAMP(CONCAT(movementDate, ' ', movementTime),'ddMMyyyy HH:mm:ss') AS event_time,
        CASE WHEN COALESCE(extorno, '0') = '1' THEN 1 ELSE 0 END AS isReversal
    FROM `azc-apsy-account-movements-encrypted`
),
matched AS (
    SELECT
        p.amount,
        p.payerReference,
        p.payerAccountReference,
        p.payeeReference,
        p.payeeAccountReference,
        p.transfer,
        p.feeReference,
        p.transaction,
        p.termId,
        p.operationNumber,
        p.operationType,
        p.orderStatusIdentifier,
        p.event_time,
        p.tupiStatus,
        MAX(CASE WHEN c.operationNumber IS NULL THEN 0 ELSE 1 END) AS coreFound,
        MAX(CASE WHEN c.isReversal = 1 THEN 1 ELSE 0 END) AS coreHasReversal,
        MAX(CASE WHEN c.isReversal = 0 THEN 1 ELSE 0 END) AS coreHasNormal,
        MAX(c.tbr) AS coreTbr,
        MAX(c.operationType) AS coreOperationType
    FROM tupi_final p
    LEFT JOIN core_final c
           ON p.operationNumber = c.operationNumber
          AND p.movementDate = c.movementDate
          AND c.event_time BETWEEN p.event_time AND p.event_time + INTERVAL '10' MINUTE
    GROUP BY
        p.operationNumber,
        p.operationType,
        p.payeeAccountReference,
        p.transfer,
        p.transaction,
        p.termId,
        p.movementDate,
        p.movementTime,
        p.orderStatusIdentifier,
        p.amount,
        p.payerReference,
        p.payeeReference,
        p.payerAccountReference,
        p.feeReference,
        p.event_time,
        p.tupiStatus
)
  select 
    amount,
    payerReference,
    payerAccountReference,
    payeeReference,
    payeeAccountReference,
    transfer,
    feeReference,
    transaction,
    termId,
    operationNumber,
    operationType,
    m.tupiStatus AS orderStatusIdentifier,
    CASE
       WHEN m.coreFound = 1
       AND NOT (m.coreHasNormal = 1 AND m.coreHasReversal = 1)
       THEN 'Aceptado'
       ELSE 'Rechazado / no encontrado'
    END AS reconciliationStatus,     
    CASE
        WHEN m.tupiStatus = 'PENDING' AND (m.coreFound = 0 OR (m.coreHasNormal = 1 AND m.coreHasReversal = 1)) THEN 'F0'
        WHEN m.tupiStatus = 'DEEMED' THEN 'F1'
        WHEN m.tupiStatus = 'PENDING' AND m.coreFound = 1 AND NOT (m.coreHasNormal = 1 AND m.coreHasReversal = 1) THEN 'F2'
        WHEN m.tupiStatus = 'ACCEPTED' AND (m.coreFound = 0 OR (m.coreHasNormal = 1 AND m.coreHasReversal = 1)) THEN 'F3'
        WHEN m.tupiStatus = 'REJECTED' AND m.coreFound = 1 AND NOT (m.coreHasNormal = 1 AND m.coreHasReversal = 1) THEN 'F4'
        ELSE 'F1'
    END AS reconciliationFlag    
FROM matched m;
```

## 4. Schemas (value, Avro)

Son los schemas del value que se compartieron. El topic destino no tiene key schema (por eso es append-only); de los topics de origen no se compartió el key.

### 4.1 `azc-apti-online-account-reconciliation`: destino (sink del `INSERT INTO`)

Record `com.bcp.apti.onlineaccountreconciliation.model.avro.OnlineAccountReconciliation`, 14 campos de primer nivel.

```json
{
  "doc": "Evento generado por el proceso de conciliación interna para consolidar la información del topico azc-apsy-account-movements-encrypted-value y azc-apti-payment-order-value",
  "fields": [
    {
      "name": "amount",
      "type": {
        "doc": "Informacion de monto de la orden de pago.",
        "fields": [
          {
            "default": null,
            "doc": "Moneda del importe de la transaccion.",
            "name": "amountCurrency",
            "type": [
              "null",
              {
                "doc": "Moneda utilizada en la transaccion.",
                "fields": [
                  {
                    "doc": "Codigo de moneda segun ISO 4217. Valores permitidos: PEN o USD.",
                    "name": "currencyCode",
                    "type": {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  }
                ],
                "name": "AmountCurrency",
                "type": "record"
              }
            ]
          },
          {
            "doc": "Importe de la transaccion expresado en la moneda indicada.",
            "name": "amountValue",
            "type": "double"
          }
        ],
        "name": "Amount",
        "type": "record"
      }
    },
    {
      "doc": "Referencia del pagador asociado a la orden de pago.",
      "name": "payerReference",
      "type": {
        "doc": "Informacion del pagador asociado a la orden de pago.",
        "fields": [
          {
            "doc": "Referencia de la parte asociada al pagador.",
            "name": "partyReference",
            "type": {
              "doc": "Referencia de la parte asociada al pagador.",
              "fields": [
                {
                  "default": null,
                  "doc": "Identificador interno del pagador. Corresponde al CIC.",
                  "name": "partyId",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Alias o direccion virtual de pago UPI del pagador.",
                  "name": "virtualPaymentAddress",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Informacion del nombre del pagador.",
                  "name": "partyName",
                  "type": [
                    "null",
                    {
                      "doc": "Nombre completo del pagador.",
                      "fields": [
                        {
                          "doc": "Nombre completo del pagador.",
                          "name": "name",
                          "type": {
                            "avro.java.string": "String",
                            "type": "string"
                          }
                        }
                      ],
                      "name": "PayerPartyName",
                      "type": "record"
                    }
                  ]
                }
              ],
              "name": "PayerPartyReference",
              "type": "record"
            }
          }
        ],
        "name": "PayerReference",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de la cuenta utilizada por el pagador.",
      "name": "payerAccountReference",
      "type": [
        "null",
        {
          "doc": "Referencia de la cuenta utilizada por el pagador.",
          "fields": [
            {
              "doc": "Referencia de la cuenta del pagador.",
              "name": "accountReference",
              "type": {
                "doc": "Referencia de la cuenta del pagador.",
                "fields": [
                  {
                    "default": [],
                    "doc": "Lista de identificaciones de la cuenta del pagador.",
                    "name": "accountIdentification",
                    "type": {
                      "items": {
                        "doc": "Identificacion de la cuenta del pagador.",
                        "fields": [
                          {
                            "doc": "Tipo de identificacion de cuenta. Valores permitidos: NumeroCuenta, CCI o UTC.",
                            "name": "accountIdentificationType",
                            "type": {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          },
                          {
                            "name": "accountIdentification",
                            "type": {
                              "doc": "Valor de identificacion de la cuenta del pagador.",
                              "fields": [
                                {
                                  "doc": "Numero o identificador de la cuenta del pagador.",
                                  "name": "identifierValue",
                                  "type": {
                                    "avro.java.string": "String",
                                    "type": "string"
                                  }
                                }
                              ],
                              "name": "PayerAccountIdentificationValue",
                              "type": "record"
                            }
                          }
                        ],
                        "name": "PayerAccountIdentificationItem",
                        "type": "record"
                      },
                      "type": "array"
                    }
                  }
                ],
                "name": "PayerAccountReferenceDetail",
                "type": "record"
              }
            },
            {
              "default": null,
              "doc": "Tipo de cuenta involucrada en la ejecucion del pago. Valores permitidos: CTAD o TCRE.",
              "name": "involvedAccountType",
              "type": [
                "null",
                {
                  "avro.java.string": "String",
                  "type": "string"
                }
              ]
            }
          ],
          "name": "PayerAccountReference",
          "type": "record"
        }
      ]
    },
    {
      "doc": "Referencia del beneficiario para notificacion.",
      "name": "payeeReference",
      "type": {
        "doc": "Referencia del beneficiario para notificacion.",
        "fields": [
          {
            "doc": "Referencia de la parte que sera notificada.",
            "name": "partyReference",
            "type": {
              "doc": "Referencia de la parte beneficiaria que recibira la notificacion.",
              "fields": [
                {
                  "default": null,
                  "doc": "Identificador interno del beneficiario. Corresponde al CIC.",
                  "name": "partyId",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Informacion del nombre del beneficiario.",
                  "name": "partyName",
                  "type": [
                    "null",
                    {
                      "doc": "Nombre completo del beneficiario.",
                      "fields": [
                        {
                          "doc": "Nombre completo del beneficiario. Dato DAC: debe ser cifrado por el productor antes de publicar el evento.",
                          "name": "name",
                          "type": {
                            "avro.java.string": "String",
                            "type": "string"
                          }
                        }
                      ],
                      "name": "PayeePartyName",
                      "type": "record"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Alias o direccion virtual de pago UPI del beneficiario.",
                  "name": "virtualPaymentAddress",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Tipo de beneficiario. Permite determinar si el pago corresponde a una persona o a un comercio.",
                  "name": "partyType",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                }
              ],
              "name": "PayeePartyReference",
              "type": "record"
            }
          },
          {
            "default": null,
            "doc": "Informacion del comercio cuando el beneficiario es una entidad.",
            "name": "merchant",
            "type": [
              "null",
              {
                "doc": "Datos del comercio beneficiario.",
                "fields": [
                  {
                    "name": "name",
                    "type": {
                      "doc": "Nombre del comercio.",
                      "fields": [
                        {
                          "default": null,
                          "doc": "Nombre de marca del comercio.",
                          "name": "brandName",
                          "type": [
                            "null",
                            {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          ]
                        }
                      ],
                      "name": "MerchantName",
                      "type": "record"
                    }
                  }
                ],
                "name": "Merchant",
                "type": "record"
              }
            ]
          }
        ],
        "name": "PayeeReference",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de la cuenta utilizada por el beneficiario.",
      "name": "payeeAccountReference",
      "type": [
        "null",
        {
          "doc": "Referencia de la cuenta utilizada por el beneficiario.",
          "fields": [
            {
              "doc": "Referencia de la cuenta del beneficiario.",
              "name": "accountReference",
              "type": {
                "doc": "Referencia de la cuenta del beneficiario.",
                "fields": [
                  {
                    "default": [],
                    "doc": "Lista de identificaciones de la cuenta del beneficiario.",
                    "name": "accountIdentification",
                    "type": {
                      "items": {
                        "doc": "Identificacion de la cuenta del beneficiario.",
                        "fields": [
                          {
                            "doc": "Tipo de identificacion de cuenta. Valores permitidos: NumeroCuenta, CCI o UTC.",
                            "name": "accountIdentificationType",
                            "type": {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          },
                          {
                            "name": "accountIdentification",
                            "type": {
                              "doc": "Valor de identificacion de la cuenta del beneficiario.",
                              "fields": [
                                {
                                  "doc": "Numero o identificador de la cuenta del beneficiario.",
                                  "name": "identifierValue",
                                  "type": {
                                    "avro.java.string": "String",
                                    "type": "string"
                                  }
                                }
                              ],
                              "name": "PayeeAccountIdentificationValue",
                              "type": "record"
                            }
                          }
                        ],
                        "name": "PayeeAccountIdentificationItem",
                        "type": "record"
                      },
                      "type": "array"
                    }
                  }
                ],
                "name": "PayeeAccountReferenceDetail",
                "type": "record"
              }
            },
            {
              "default": null,
              "doc": "Tipo de cuenta involucrada en la ejecucion del pago. Valores permitidos: CTAD o TCRE.",
              "name": "involvedAccountType",
              "type": [
                "null",
                {
                  "avro.java.string": "String",
                  "type": "string"
                }
              ]
            }
          ],
          "name": "PayeeAccountReference",
          "type": "record"
        }
      ]
    },
    {
      "name": "transfer",
      "type": {
        "doc": "Informacion de la transferencia asociada a la orden.",
        "fields": [
          {
            "default": null,
            "doc": "Hora de operacion en formato HH:mm:ss.",
            "name": "movementTime",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          },
          {
            "default": null,
            "doc": "Fecha de operacion en formato ddMMyyyy.",
            "name": "movementDate",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          },
          {
            "default": null,
            "doc": "Codigo de referencia del pago generado por el participante.",
            "name": "referenceId",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          }
        ],
        "name": "Transfer",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de las tarifas aplicadas a la transferencia.",
      "name": "feeReference",
      "type": [
        "null",
        {
          "doc": "Informacion de las tarifas aplicadas a la transferencia.",
          "fields": [
            {
              "default": [],
              "doc": "Lista de tarifas aplicadas a la transferencia.",
              "name": "feeRate",
              "type": {
                "items": {
                  "doc": "Detalle de la tarifa aplicada a la transferencia.",
                  "fields": [
                    {
                      "default": null,
                      "doc": "Tipo de tarifa aplicada a la transferencia.",
                      "name": "rateType",
                      "type": [
                        "null",
                        {
                          "avro.java.string": "String",
                          "type": "string"
                        }
                      ]
                    },
                    {
                      "default": null,
                      "doc": "Valor de la comision.",
                      "name": "rateValue",
                      "type": [
                        "null",
                        {
                          "avro.java.string": "String",
                          "type": "string"
                        }
                      ]
                    }
                  ],
                  "name": "FeeRate",
                  "type": "record"
                },
                "type": "array"
              }
            }
          ],
          "name": "FeeReference",
          "type": "record"
        }
      ]
    },
    {
      "doc": "Informacion de la transaccion asociada a la orden de pago.",
      "name": "transaction",
      "type": {
        "doc": "Bloque transaccional de la orden de pago.",
        "fields": [
          {
            "doc": "Identificador unico de la transaccion recibido desde los topicos de credito y debito.",
            "name": "id",
            "type": {
              "avro.java.string": "String",
              "type": "string"
            }
          }
        ],
        "name": "Transaction",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Identificador del terminal.",
      "name": "termId",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "default": null,
      "doc": "Numero de la operacion utilizado para conciliacion.",
      "name": "operationNumber",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "default": null,
      "doc": "Tipo de operacion.",
      "name": "operationType",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "doc": "Estado de la orden para la notificacion.",
      "name": "orderStatusIdentifier",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Estado en Systematics de la orden para la notificacion.",
      "name": "reconciliationStatus",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Flag del estado de conciliación interna.",
      "name": "reconciliationFlag",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    }
  ],
  "name": "OnlineAccountReconciliation",
  "namespace": "com.bcp.apti.onlineaccountreconciliation.model.avro",
  "type": "record"
}
```

### 4.2 `azc-apti-payment-order`: origen: órdenes de pago (TUPI)

Record `com.bcp.apti.paymentordernotifications.model.avro.PaymentOrderNotification`, 12 campos de primer nivel.

```json
{
  "doc": "Evento de notificacion para ordenes de pago.",
  "fields": [
    {
      "name": "amount",
      "type": {
        "doc": "Informacion de monto de la orden de pago.",
        "fields": [
          {
            "default": null,
            "doc": "Moneda del importe de la transaccion.",
            "name": "amountCurrency",
            "type": [
              "null",
              {
                "doc": "Moneda utilizada en la transaccion.",
                "fields": [
                  {
                    "doc": "Codigo de moneda segun ISO 4217. Valores permitidos: PEN o USD.",
                    "name": "currencyCode",
                    "type": {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  }
                ],
                "name": "AmountCurrency",
                "type": "record"
              }
            ]
          },
          {
            "doc": "Importe de la transaccion expresado en la moneda indicada.",
            "name": "amountValue",
            "type": "double"
          }
        ],
        "name": "Amount",
        "type": "record"
      }
    },
    {
      "doc": "Referencia del pagador asociado a la orden de pago.",
      "name": "payerReference",
      "type": {
        "doc": "Informacion del pagador asociado a la orden de pago.",
        "fields": [
          {
            "doc": "Referencia de la parte asociada al pagador.",
            "name": "partyReference",
            "type": {
              "doc": "Referencia de la parte asociada al pagador.",
              "fields": [
                {
                  "default": null,
                  "doc": "Identificador interno del pagador. Corresponde al CIC.",
                  "name": "partyId",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Alias o direccion virtual de pago UPI del pagador.",
                  "name": "virtualPaymentAddress",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Informacion del nombre del pagador.",
                  "name": "partyName",
                  "type": [
                    "null",
                    {
                      "doc": "Nombre completo del pagador.",
                      "fields": [
                        {
                          "doc": "Nombre completo del pagador.",
                          "name": "name",
                          "type": {
                            "avro.java.string": "String",
                            "type": "string"
                          }
                        }
                      ],
                      "name": "PayerPartyName",
                      "type": "record"
                    }
                  ]
                }
              ],
              "name": "PayerPartyReference",
              "type": "record"
            }
          }
        ],
        "name": "PayerReference",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de la cuenta utilizada por el pagador.",
      "name": "payerAccountReference",
      "type": [
        "null",
        {
          "doc": "Referencia de la cuenta utilizada por el pagador.",
          "fields": [
            {
              "doc": "Referencia de la cuenta del pagador.",
              "name": "accountReference",
              "type": {
                "doc": "Referencia de la cuenta del pagador.",
                "fields": [
                  {
                    "default": [],
                    "doc": "Lista de identificaciones de la cuenta del pagador.",
                    "name": "accountIdentification",
                    "type": {
                      "items": {
                        "doc": "Identificacion de la cuenta del pagador.",
                        "fields": [
                          {
                            "doc": "Tipo de identificacion de cuenta. Valores permitidos: NumeroCuenta, CCI o UTC.",
                            "name": "accountIdentificationType",
                            "type": {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          },
                          {
                            "name": "accountIdentification",
                            "type": {
                              "doc": "Valor de identificacion de la cuenta del pagador.",
                              "fields": [
                                {
                                  "doc": "Numero o identificador de la cuenta del pagador.",
                                  "name": "identifierValue",
                                  "type": {
                                    "avro.java.string": "String",
                                    "type": "string"
                                  }
                                }
                              ],
                              "name": "PayerAccountIdentificationValue",
                              "type": "record"
                            }
                          }
                        ],
                        "name": "PayerAccountIdentificationItem",
                        "type": "record"
                      },
                      "type": "array"
                    }
                  }
                ],
                "name": "PayerAccountReferenceDetail",
                "type": "record"
              }
            },
            {
              "default": null,
              "doc": "Tipo de cuenta involucrada en la ejecucion del pago. Valores permitidos: CTAD o TCRE.",
              "name": "involvedAccountType",
              "type": [
                "null",
                {
                  "avro.java.string": "String",
                  "type": "string"
                }
              ]
            }
          ],
          "name": "PayerAccountReference",
          "type": "record"
        }
      ]
    },
    {
      "doc": "Referencia del beneficiario para notificacion.",
      "name": "payeeReference",
      "type": {
        "doc": "Referencia del beneficiario para notificacion.",
        "fields": [
          {
            "doc": "Referencia de la parte que sera notificada.",
            "name": "partyReference",
            "type": {
              "doc": "Referencia de la parte beneficiaria que recibira la notificacion.",
              "fields": [
                {
                  "default": null,
                  "doc": "Identificador interno del beneficiario. Corresponde al CIC.",
                  "name": "partyId",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Informacion del nombre del beneficiario.",
                  "name": "partyName",
                  "type": [
                    "null",
                    {
                      "doc": "Nombre completo del beneficiario.",
                      "fields": [
                        {
                          "doc": "Nombre completo del beneficiario. Dato DAC: debe ser cifrado por el productor antes de publicar el evento.",
                          "name": "name",
                          "type": {
                            "avro.java.string": "String",
                            "type": "string"
                          }
                        }
                      ],
                      "name": "PayeePartyName",
                      "type": "record"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Alias o direccion virtual de pago UPI del beneficiario.",
                  "name": "virtualPaymentAddress",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                },
                {
                  "default": null,
                  "doc": "Tipo de beneficiario. Permite determinar si el pago corresponde a una persona o a un comercio.",
                  "name": "partyType",
                  "type": [
                    "null",
                    {
                      "avro.java.string": "String",
                      "type": "string"
                    }
                  ]
                }
              ],
              "name": "PayeePartyReference",
              "type": "record"
            }
          },
          {
            "default": null,
            "doc": "Informacion del comercio cuando el beneficiario es una entidad.",
            "name": "merchant",
            "type": [
              "null",
              {
                "doc": "Datos del comercio beneficiario.",
                "fields": [
                  {
                    "name": "name",
                    "type": {
                      "doc": "Nombre del comercio.",
                      "fields": [
                        {
                          "default": null,
                          "doc": "Nombre de marca del comercio.",
                          "name": "brandName",
                          "type": [
                            "null",
                            {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          ]
                        }
                      ],
                      "name": "MerchantName",
                      "type": "record"
                    }
                  }
                ],
                "name": "Merchant",
                "type": "record"
              }
            ]
          }
        ],
        "name": "PayeeReference",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de la cuenta utilizada por el beneficiario.",
      "name": "payeeAccountReference",
      "type": [
        "null",
        {
          "doc": "Referencia de la cuenta utilizada por el beneficiario.",
          "fields": [
            {
              "doc": "Referencia de la cuenta del beneficiario.",
              "name": "accountReference",
              "type": {
                "doc": "Referencia de la cuenta del beneficiario.",
                "fields": [
                  {
                    "default": [],
                    "doc": "Lista de identificaciones de la cuenta del beneficiario.",
                    "name": "accountIdentification",
                    "type": {
                      "items": {
                        "doc": "Identificacion de la cuenta del beneficiario.",
                        "fields": [
                          {
                            "doc": "Tipo de identificacion de cuenta. Valores permitidos: NumeroCuenta, CCI o UTC.",
                            "name": "accountIdentificationType",
                            "type": {
                              "avro.java.string": "String",
                              "type": "string"
                            }
                          },
                          {
                            "name": "accountIdentification",
                            "type": {
                              "doc": "Valor de identificacion de la cuenta del beneficiario.",
                              "fields": [
                                {
                                  "doc": "Numero o identificador de la cuenta del beneficiario.",
                                  "name": "identifierValue",
                                  "type": {
                                    "avro.java.string": "String",
                                    "type": "string"
                                  }
                                }
                              ],
                              "name": "PayeeAccountIdentificationValue",
                              "type": "record"
                            }
                          }
                        ],
                        "name": "PayeeAccountIdentificationItem",
                        "type": "record"
                      },
                      "type": "array"
                    }
                  }
                ],
                "name": "PayeeAccountReferenceDetail",
                "type": "record"
              }
            },
            {
              "default": null,
              "doc": "Tipo de cuenta involucrada en la ejecucion del pago. Valores permitidos: CTAD o TCRE.",
              "name": "involvedAccountType",
              "type": [
                "null",
                {
                  "avro.java.string": "String",
                  "type": "string"
                }
              ]
            }
          ],
          "name": "PayeeAccountReference",
          "type": "record"
        }
      ]
    },
    {
      "name": "transfer",
      "type": {
        "doc": "Informacion de la transferencia asociada a la orden.",
        "fields": [
          {
            "default": null,
            "doc": "Hora de operacion en formato HH:mm:ss.",
            "name": "movementTime",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          },
          {
            "default": null,
            "doc": "Fecha de operacion en formato ddMMyyyy.",
            "name": "movementDate",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          },
          {
            "default": null,
            "doc": "Codigo de referencia del pago generado por el participante.",
            "name": "referenceId",
            "type": [
              "null",
              {
                "avro.java.string": "String",
                "type": "string"
              }
            ]
          }
        ],
        "name": "Transfer",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Referencia de las tarifas aplicadas a la transferencia.",
      "name": "feeReference",
      "type": [
        "null",
        {
          "doc": "Informacion de las tarifas aplicadas a la transferencia.",
          "fields": [
            {
              "default": [],
              "doc": "Lista de tarifas aplicadas a la transferencia.",
              "name": "feeRate",
              "type": {
                "items": {
                  "doc": "Detalle de la tarifa aplicada a la transferencia.",
                  "fields": [
                    {
                      "default": null,
                      "doc": "Tipo de tarifa aplicada a la transferencia.",
                      "name": "rateType",
                      "type": [
                        "null",
                        {
                          "avro.java.string": "String",
                          "type": "string"
                        }
                      ]
                    },
                    {
                      "default": null,
                      "doc": "Valor de la comision.",
                      "name": "rateValue",
                      "type": [
                        "null",
                        {
                          "avro.java.string": "String",
                          "type": "string"
                        }
                      ]
                    }
                  ],
                  "name": "FeeRate",
                  "type": "record"
                },
                "type": "array"
              }
            }
          ],
          "name": "FeeReference",
          "type": "record"
        }
      ]
    },
    {
      "doc": "Informacion de la transaccion asociada a la orden de pago.",
      "name": "transaction",
      "type": {
        "doc": "Bloque transaccional de la orden de pago.",
        "fields": [
          {
            "doc": "Identificador unico de la transaccion recibido desde los topicos de credito y debito.",
            "name": "id",
            "type": {
              "avro.java.string": "String",
              "type": "string"
            }
          }
        ],
        "name": "Transaction",
        "type": "record"
      }
    },
    {
      "default": null,
      "doc": "Identificador del terminal.",
      "name": "termId",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "default": null,
      "doc": "Numero de la operacion utilizado para conciliacion.",
      "name": "operationNumber",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "default": null,
      "doc": "Tipo de operacion.",
      "name": "operationType",
      "type": [
        "null",
        {
          "avro.java.string": "String",
          "type": "string"
        }
      ]
    },
    {
      "doc": "Estado de la orden para la notificacion.",
      "name": "orderStatusIdentifier",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    }
  ],
  "name": "PaymentOrderNotification",
  "namespace": "com.bcp.apti.paymentordernotifications.model.avro",
  "type": "record"
}
```

### 4.3 `azc-apsy-account-movements-encrypted`: origen: movimientos del core

Record `com.bcp.apsy.accountmovements.model.avro.AccountMovementsEncrypted`, 22 campos de primer nivel.

```json
{
  "doc": "Datos monetarios de movimientos de cuenta (datos DAC encriptados)",
  "fields": [
    {
      "doc": "Nombre de archivo (IMMEM01 / STMEM01)",
      "name": "fileName",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Cuenta formato comercial encriptado",
      "name": "accountNumber",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Estado de cuenta final",
      "name": "finalAccountStatus",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Monto de Operación (se obtiene de la diferencia entre saldo final-saldo inicial)",
      "name": "movementAmount",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Balance final disponible",
      "name": "finalBalance",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Hora de operación (formato HH:MM:SS)",
      "name": "movementTime",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Fecha de operación (formato DDMMAAAA)",
      "name": "movementDate",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Identificador de terminal",
      "name": "termId",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Valor CARU",
      "name": "tbr",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Código de Transacción",
      "name": "transactionCode",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Usuario que realizo la operacion",
      "name": "operationUser",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Monto de retención (en caso no sea una operación de retención va el valor en ceros)",
      "name": "amountRetentions",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Flag de operación monetaria (0=no monetaria, 1=monetaria)",
      "name": "flagMonetaryOperation",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Flag de operación en next day (0=horario de oficina, 1=horario en nextday)",
      "name": "flagNextDay",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Fecha Valuta (backdate) (formato DDMMAAAA)",
      "name": "valutaDate",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Descripción de la transacción (glosa)",
      "name": "operationReference",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Sucursal-Agencia Operativa",
      "name": "agencyBranchCode",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Identifica el número de transacción que permitirá conciliar la información que viene del tópico azc-apsy-account-movements (verde) y del tópico azc-apsy-virtual-account-movements (amarillo)",
      "name": "operationNumber",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Flag de extorno",
      "name": "extorno",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Flag de debito o credito",
      "name": "operationType",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Valores del origen de la transaccion",
      "name": "trxOrigin",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    },
    {
      "doc": "Codigo del producto",
      "name": "productCode",
      "type": {
        "avro.java.string": "String",
        "type": "string"
      }
    }
  ],
  "name": "AccountMovementsEncrypted",
  "namespace": "com.bcp.apsy.accountmovements.model.avro",
  "type": "record"
}
```

## 5. Correo de diagnóstico

**Asunto:** Diagnóstico del error en el statement de conciliación

Hola equipo,

Desde PEVE revisamos el error que aparece al desplegar el statement que escribe en `azc-apti-online-account-reconciliation` ("does not support consuming update and delete changes"). Les compartimos lo que encontramos.

Por el lado de la plataforma está todo en orden: el cluster, los topics, los permisos y el compute pool de Flink funcionan correctamente. El error viene de cómo está construida la consulta del statement.

Por el LEFT JOIN y el GROUP BY, Flink no entrega un único resultado por orden: lo va corrigiendo a medida que llegan los movimientos del core. Por ejemplo, una orden puede salir primero como "no encontrado", luego pasar a "Aceptado" y después a "Rechazado" si llega un extorno. El topic destino no tiene key, así que solo acepta mensajes nuevos y no puede recibir esas correcciones. Por eso Flink rechaza el statement apenas lo compila.

También notamos que la ventana de 10 minutos del join nunca llega a cerrarse, porque el event_time se calcula a partir de strings y no tiene watermark. Eso hace que Flink guarde todas las órdenes y movimientos sin límite, lo que con el tiempo puede afectar el consumo del compute pool.

Como es un tema de la lógica del statement, el ajuste tendría que venir de su lado. Les adjuntamos un documento con el detalle y un diagrama del flujo para facilitar la revisión. Si necesitan apoyo con algo de la plataforma, por ejemplo crear un topic o revisar la configuración del statement, con gusto los ayudamos.

Saludos,
[Tu nombre]
Equipo PEVE
