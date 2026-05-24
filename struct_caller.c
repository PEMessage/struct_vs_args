struct packet {
    int inlen;
    int *inptr;
    int outlen;
    int *outptr;
};

extern int foo_struct(struct packet p);

int caller_struct(int a, int *b, int c, int *d)
{
    struct packet p = { a, b, c, d };
    return foo_struct(p);
}
