/* Read nc3test.nc (netCDF classic, written by netcdf-c) through HDF4's SD API. */
#include <stdio.h>
#include "mfhdf.h"

int main(void)
{
    int32 v[3], r[2], start[1] = {0}, edges[1] = {3}, redges[1] = {2};
    int32 sd = SDstart("nc3test.nc", DFACC_READ), ds;
    if (sd == FAIL) return 1;
    if ((ds = SDselect(sd, 0)) == FAIL) return 2;
    if (SDreaddata(ds, start, NULL, edges, v) == FAIL) return 3;
    if (SDendaccess(ds) == FAIL) return 4;
    /* r is the only, 1-D record variable: HDF4's simple record-I/O path. */
    if ((ds = SDselect(sd, 1)) == FAIL) return 6;
    if (SDreaddata(ds, start, NULL, redges, r) == FAIL) return 7;
    if (SDendaccess(ds) == FAIL || SDend(sd) == FAIL) return 8;
    if (r[0] != 10 || r[1] != 20) {
        printf("read r %d %d\n", (int)r[0], (int)r[1]);
        return 9;
    }
    if (v[0] != 1 || v[1] != -2 || v[2] != 2147483647) {
        printf("read %d %d %d\n", (int)v[0], (int)v[1], (int)v[2]);
        return 5;
    }
    printf("HDF4 netCDF-classic read OK\n");
    return 0;
}
