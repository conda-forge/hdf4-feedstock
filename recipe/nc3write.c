/* Header rewrites of a netCDF-classic file through HDF4's SD API: replacing an
   attribute in place must work; adding one (the header would grow into the data,
   which HDF4 does not move) must fail, leave the file intact and still close
   it.  netcdf-c's ncdump checks the file afterwards. */
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include "mfhdf.h"

static int next_fd(void)
{
    int fd = open("/dev/null", O_RDONLY);
    close(fd);
    return fd;
}

static int check(const char *path, int32 want_a)
{
    int32 a, v[3], start[1] = {0}, edges[1] = {3};
    int32 sd = SDstart(path, DFACC_READ), ds;
    if (sd == FAIL || (ds = SDselect(sd, 0)) == FAIL) return 1;
    if (SDreadattr(ds, SDfindattr(ds, "a"), &a) == FAIL || a != want_a) return 2;
    if (SDreaddata(ds, start, NULL, edges, v) == FAIL) return 3;
    if (v[0] != 1 || v[1] != -2 || v[2] != 2147483647) return 4;
    if (SDfindattr(sd, "g") != FAIL) return 5;
    if (SDendaccess(ds) == FAIL || SDend(sd) == FAIL) return 6;
    return 0;
}

int main(int argc, char **argv)
{
    int32 seven = 7, sd, ds;
    int rc, fd;
    if (argc != 2) return 1;

    if ((sd = SDstart(argv[1], DFACC_RDWR)) == FAIL) return 10;
    if ((ds = SDselect(sd, 0)) == FAIL) return 11;
    if (SDsetattr(ds, "a", DFNT_INT32, 1, &seven) == FAIL) return 12;
    if (SDendaccess(ds) == FAIL || SDend(sd) == FAIL) return 13;
    if ((rc = check(argv[1], 7)) != 0) return 20 + rc;

    fd = next_fd();
    if ((sd = SDstart(argv[1], DFACC_RDWR)) == FAIL) return 30;
    if (SDsetattr(sd, "g", DFNT_CHAR8, 2, "hi") == FAIL) return 31;
    if (SDend(sd) != FAIL) return 32;  /* must refuse to grow over the data */
    if (next_fd() != fd) return 33;    /* ...and still close the file */
    if ((rc = check(argv[1], 7)) != 0) return 40 + rc;

    printf("HDF4 netCDF-classic header rewrite OK\n");
    return 0;
}
