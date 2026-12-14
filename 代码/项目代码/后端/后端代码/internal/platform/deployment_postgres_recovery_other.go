//go:build !darwin

// Created by Jobs on 2026年12月12日，星期六.
package platform

import (
	"context"
	"io"

	"github.com/jackc/pgx/v5/pgconn"
)

func startLocalDeploymentPostgres(context.Context, *pgconn.Config, deploymentStorageReceipt, io.Writer) (bool, error) {
	return false, nil
}
