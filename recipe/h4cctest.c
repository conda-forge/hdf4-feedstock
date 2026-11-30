/* Write an int32 SDS through the SD API, read it back, exit nonzero on mismatch. */
#include <stdio.h>
#include "mfhdf.h"

int main(void)
{
    int32 v[4] = {2147483647, -2147483647, 42, 0}, r[4] = {0};
    int32 dims[1] = {4}, start[1] = {0};
    HEclear();  /* reads exported data (error_top): fails to link on Windows without dllimport */
    int32 f = SDstart("h4cctest.hdf", DFACC_CREATE);
    int32 s = SDcreate(f, "v", DFNT_INT32, 1, dims);
    if (f < 0 || s < 0 || SDwritedata(s, start, NULL, dims, v) < 0) return 1;
    SDendaccess(s); SDend(f);
    f = SDstart("h4cctest.hdf", DFACC_READ);
    s = SDselect(f, 0);
    if (f < 0 || s < 0 || SDreaddata(s, start, NULL, dims, r) < 0) return 2;
    SDendaccess(s); SDend(f);
    for (int i = 0; i < 4; i++) if (r[i] != v[i]) return 3;
    puts("HDF4 C SD round-trip OK");
    return 0;
}
